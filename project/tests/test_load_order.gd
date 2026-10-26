extends ManagerTestCase
## Unchanged 1.1 recording for discovery/refresh. Edited profiles and planned chain.check are drafts.


func test_move_keys_controller_and_display_only_separators() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	editor.add_layer(model.records[1])
	check_equal(ManagerModel.rows(editor.draft.get("layers")).size(), 2, "add discovered layer")
	check_equal(str(editor.draft["order_source"]), "player", "any edit marks player order")
	var key: InputEventKey = InputEventKey.new()
	key.pressed = true
	key.alt_pressed = true
	key.keycode = KEY_UP
	tree._gui_input(key)
	check_equal(ManagerModel.rows(editor.draft["layers"])[0]["key"], "mods:Parent", "Alt+Up moves selected layer")
	var shoulder: InputEventJoypadButton = InputEventJoypadButton.new()
	shoulder.pressed = true
	shoulder.button_index = JOY_BUTTON_RIGHT_SHOULDER
	tree._gui_input(shoulder)
	check_equal(ManagerModel.rows(editor.draft["layers"])[1]["key"], "mods:Parent", "controller moves selected layer")
	# Drag routes to the same operation; fixed bases carry no editable index.
	tree.move_requested.emit(1, 0)
	check_equal(ManagerModel.rows(editor.draft["layers"])[0]["key"], "mods:Parent", "drag signal preserves explicit order")
	var before: Array[Dictionary] = ManagerModel.rows(editor.draft["layers"]).duplicate(true)
	var label: LineEdit = screen.get_node("%SeparatorLabel") as LineEdit
	label.text = "My group"
	editor.add_separator()
	check_equal(editor.draft["layers"], before, "separator never changes loading")
	check_equal(ManagerModel.rows(editor.draft["separators"]).size(), 1, "separator saved as presentation data")
	var separator: TreeItem = tree.get_root().get_child(0)
	separator.select(0)
	editor.remove_separator()
	check(ManagerModel.rows(editor.draft["separators"]).is_empty(), "selected separator removable")
	tree.get_root().get_child(0).select(0)
	editor.remove_selected()
	check_equal(ManagerModel.rows(editor.draft["layers"]).size(), 1, "remove only selected layer")
	var play: Button = screen.get_node("%Play") as Button
	check(play.disabled, "unsaved order cannot launch old selected profile")
	var base: TreeItem = tree.get_root().get_child(1)
	base.select(0)
	editor.remove_selected()
	check_equal(ManagerModel.rows(editor.draft["layers"]).size(), 1, "fixed base cannot be removed")
	screen.free()
	_finish(model)


func test_player_order_saved_unchanged_on_11_without_invented_checks() -> void:
	var profile: Dictionary = _player_profile()
	_draft_profile(profile)
	var plan: Array[Dictionary] = []
	_add(plan, "profile.save", {"profile": profile}, 5)
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	var model: ManagerModel = _open(plan, true, false, 4, _chain_bootstrap())
	model.save_order(profile)
	_pump(model)
	check(_transport.is_draft, "new profile responses marked draft")
	check_equal(model.selected, ManagerModel.object(JSON.parse_string(JSON.stringify(profile))), "service profile preserves reversed order and separators")
	check_contains(model.banner, "Order not checked", "1.1 fallback is explicit")
	check(model.can_play(), "1.1 player profile remains usable")
	_finish(model)


func test_draft_check_warnings_require_explicit_acceptance_and_service_recheck() -> void:
	_enable_check()
	var profile: Dictionary = _player_profile()
	_draft_profile(profile)
	var warnings: Array[Dictionary] = [{"code": "DRAFT-ORDER", "key": "mods:Parent", "message": "Dependency is above its child"}]
	_draft_responses[20] = {"id": 20, "result": {"launchable": false, "rows": [], "warnings": warnings}}
	_draft_responses[21] = {"id": 21, "result": {"launchable": true, "rows": [], "warnings": warnings}}
	var plan: Array[Dictionary] = []
	var layers: Array[Dictionary] = [{"key": "mods:Parent"}, {"key": "mods:Leaf"}]
	_add(plan, "chain.check", {"layers": layers, "accepted_warnings": []}, 20)
	_add(plan, "chain.check", {"layers": layers, "accepted_warnings": ["DRAFT-ORDER"]}, 21)
	_add(plan, "profile.save", {"profile": profile}, 5)
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	_add(plan, "chain.check", {"layers": layers, "accepted_warnings": ["DRAFT-ORDER"]}, 21)
	var model: ManagerModel = _open(plan, true, false, 4, _chain_bootstrap())
	model.save_order(profile)
	_pump(model)
	check(not model.can_play(), "service veto prevents Play")
	check_equal(model.selected.get("order_source"), "chain", "warning did not save draft")
	check_contains(model.banner, "DRAFT-ORDER", "service code shown verbatim")
	check_contains(model.banner, "Dependency is above its child", "service message shown verbatim")
	var screen: ManagerScreen = _screen(model)
	var accept: Button = screen.get_node("%AcceptOrderWarnings") as Button
	check(accept.visible and not accept.disabled, "service warnings expose explicit acceptance control")
	accept.pressed.emit()
	_pump(model)
	screen.free()
	check(model.can_play(), "only service recheck permits Play")
	check_equal(model.selected, ManagerModel.object(JSON.parse_string(JSON.stringify(profile))), "accepted order saved exactly")
	_finish(model)


func test_workshop_links_are_explicit_shell_actions_and_refresh_is_manual() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_discovery(plan)
	_list_load(plan)
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var tree: Tree = screen.get_node("%Layers") as Tree
	var opened: PackedStringArray = PackedStringArray()
	var opener: Callable = func(url: String) -> int:
		opened.append(url)
		return OK
	screen.shell_open = opener
	editor.shell_open = opener
	editor.add_layer({"key": "workshop:3229239424", "root": "<fixture>/workshop"})
	editor.open_workshop()
	var browse: Button = screen.get_node("%BrowseWorkshop") as Button
	browse.pressed.emit()
	check_equal(opened, PackedStringArray(["steam://url/CommunityFilePage/3229239424", "steam://url/SteamWorkshopPage/32470"]), "only exact W1 links opened")
	_pump(model)
	check_equal(model.client.pending_count(), 0, "returning from Steam sends no requests")
	tree.get_root().get_child(0).select(0)
	check(editor.workshop_url().is_empty(), "local layer has no Workshop action")
	# Revert draft before refreshing; the real recorded two-page discovery is replayed.
	var revert: Button = screen.get_node("%RevertOrder") as Button
	revert.pressed.emit()
	_pump(model)
	model.refresh()
	_pump(model)
	check_equal(model.records.size(), 2, "Refresh replaces discovery through service")
	screen.free()
	_finish(model)


func test_acceptance_does_not_survive_a_different_order() -> void:
	var gate: PlayerOrderCheck = PlayerOrderCheck.new()
	gate.params(_player_profile())
	gate.read({"launchable": false, "warnings": [{"code": "DRAFT-ORDER", "message": "Review"}]})
	gate.accept()
	var different: Dictionary = _player_profile()
	different["layers"] = []
	check_equal(gate.params(different)["accepted_warnings"], [], "edited order loses acceptance")


func test_removed_parent_warning_is_only_the_service_result() -> void:
	_enable_check()
	var profile: Dictionary = _player_profile()
	profile["layers"] = [ManagerModel.rows(_result(4)["layers"])[0]]
	_draft_profile(profile)
	_draft_responses[20] = {"id": 20, "result": {"launchable": false, "rows": [],
		"warnings": [{"code": "DRAFT-MISSING-PARENT", "key": "mods:Parent", "message": "Parent removed from order"}]}}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.check", {"layers": [{"key": "mods:Leaf"}], "accepted_warnings": []}, 20)
	var model: ManagerModel = _open(plan, true, false, 4, _chain_bootstrap())
	model.save_order(profile)
	_pump(model)
	check_contains(model.banner, "DRAFT-MISSING-PARENT", "missing parent comes from service")
	check(not model.can_play(), "vetoed order cannot play")
	check(model.order_check.can_accept(), "player can ask service to accept warnings")
	_finish(model)


func test_check_transport_error_cannot_be_accepted() -> void:
	_enable_check()
	var profile: Dictionary = _player_profile()
	_draft_responses[20] = {"id": 20, "error": {"code": "EAWR-MODS-SVC-0005", "message": "Invalid order"}}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.check", {"layers": [{"key": "mods:Parent"}, {"key": "mods:Leaf"}], "accepted_warnings": []}, 20)
	var model: ManagerModel = _open(plan, true)
	model.save_order(profile)
	_pump(model)
	check(not model.busy and not model.can_play(), "failed request releases controls and blocks Play")
	check(not model.order_check.can_accept(), "transport errors cannot be accepted as warnings")
	check_contains(model.banner, "EAWR-MODS-SVC-0005", "error retained")
	_finish(model)


func test_revert_revalidates_saved_profile_after_draft_veto() -> void:
	_enable_check()
	_draft_responses[20] = {"id": 20, "result": {"launchable": false, "rows": [],
		"warnings": [{"code": "DRAFT-ORDER", "message": "Review order"}]}}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.check", {"layers": [{"key": "mods:Leaf"}, {"key": "mods:Parent"}], "accepted_warnings": []}, 20)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	_add(plan, "chain.resolve", _resolve_params(), 4)
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(model.records[1])
	model.save_order(editor.draft)
	_pump(model)
	check(not model.can_play() and editor.dirty, "veto keeps draft for correction")
	var revert: Button = screen.get_node("%RevertOrder") as Button
	revert.pressed.emit()
	_pump(model)
	check(model.can_play(), "Revert restores service-validated saved profile")
	check(not editor.dirty, "Revert discards local edits")
	check(not model.order_check.can_accept(), "old draft warnings no longer actionable")
	screen.free()
	_finish(model)


func _player_profile() -> Dictionary:
	var profile: Dictionary = _profile()
	var layers: Array[Dictionary] = ManagerModel.rows(_result(4)["layers"])
	layers.reverse()
	profile["layers"] = layers
	profile["order_source"] = "player"
	profile["separators"] = [{"before": 0, "label": "My group"}]
	return profile


func _draft_profile(profile: Dictionary) -> void:
	_draft_responses[5] = {"id": 5, "result": {"profile": profile}}
	var loaded: Dictionary = _response(7)
	ManagerModel.object(loaded["result"])["profile"] = profile
	_draft_responses[7] = loaded


func _chain_bootstrap() -> Array[Dictionary]:
	# Initial chain profile remains the unchanged 1.1 response even when edited save/load is a draft.
	_draft_responses[30] = {"id": 30, "result": _result(7).duplicate(true)}
	var initial: Dictionary = _profile()
	initial["order_source"] = "chain"
	initial["layers"] = [ManagerModel.rows(_result(4)["layers"])[0]]
	initial["separators"] = []
	ManagerModel.object(_draft_responses[30]["result"])["profile"] = initial
	var boot: Array[Dictionary] = []
	_discovery(boot)
	_add(boot, "profile.list", {}, 6)
	_add(boot, "profile.load", {"id": "fixture"}, 30)
	_add(boot, "chain.resolve", _resolve_params(), 4)
	return boot


func _enable_check() -> void:
	_draft_protocol = "1.2"
	var hello: Dictionary = _response(1)
	var result: Dictionary = ManagerModel.object(hello["result"])
	result["capabilities"] = ["chain.check", "chain.resolve", "game.find", "hello", "mods.discover", "profile.delete", "profile.list", "profile.load", "profile.save", "shutdown"]
	result["protocol"] = {"major": 1, "minor": 2}
	_draft_responses[1] = hello

extends OrderTestCase
## Recorded 1.2 discovery/check responses with synthetic profile presentation sequences.


func test_add_selection_survives_repeated_and_unrelated_updates() -> void:
	var model: ManagerModel = _open([], true)
	model.records.append({"key": "mods:Third", "name": "Third", "kind": "manual"})
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var choice: OptionButton = screen.get_node("%AddLayerChoice") as OptionButton
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	choice.select(1)
	var key: String = str(editor._available[choice.selected].get("key"))
	var row: TreeItem = tree.get_root().get_first_child()
	for unused: int in 5:
		model.changed.emit()
		check(tree.get_root().get_first_child() == row, "unchanged push retains tree")
		check_equal(str(editor._available[choice.selected].get("key")), key, "unchanged push retains choice")
	model.banner = "unrelated update"
	model.changed.emit()
	check(tree.get_root().get_first_child() == row, "unrelated update retains tree")
	check_equal(str(editor._available[choice.selected].get("key")), key, "unrelated update retains choice")
	model.records.push_front({"key": "mods:New", "name": "New", "kind": "manual"})
	model.changed.emit()
	check_equal(str(editor._available[choice.selected].get("key")), key, "changed choices retain identity")
	screen.free()
	_finish(model)


func test_order_rows_refresh_for_actual_changes() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	var key: String = str(ManagerState.rows(editor.draft.get("layers"))[0].get("key"))
	model.file_conflicts.ready = true
	model.file_conflicts.layers = [{"key": key, "wins": 3}]
	model.file_conflicts.changed.emit()
	var row: TreeItem = tree.get_root().get_first_child()
	check_contains(row.get_tooltip_text(LoadOrderTree.COL_NAME), "+3", "conflict flags refresh")
	model.rename_layer(key, "Renamed test layer")
	row = tree.get_root().get_first_child()
	check_equal(row.get_text(LoadOrderTree.COL_NAME).trim_suffix(" ⚠"), "Renamed test layer", "rename refreshes row")
	row.set_checked(1, false)
	row.set_text(2, "stale row")
	editor._toggle_row(row)
	check_equal(ManagerState.rows(editor.draft.get("layers"))[0].get("enabled"), false, "toggle updates draft")
	row = tree.get_root().get_first_child()
	check_equal(row.get_text(LoadOrderTree.COL_NAME).trim_suffix(" ⚠"), "Renamed test layer", "toggle rebuilds row")
	check(not row.is_checked(1), "enable toggle refreshes row")
	editor.add_layer(model.records[1])
	check_equal(ManagerState.rows(editor.draft.get("layers")).size(), 2, "add refreshes layers")
	check_equal(tree.get_root().get_child(1).get_metadata(0), 1, "added layer has a row")
	editor.remove_selected()
	check_equal(ManagerState.rows(editor.draft.get("layers")).size(), 1, "remove refreshes layers")
	check(not tree.get_root().get_child(1).get_metadata(0) is int, "removed layer row is gone")
	screen.free()
	_finish(model)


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
	await tree.get_tree().process_frame
	var shoulder: InputEventJoypadButton = InputEventJoypadButton.new()
	shoulder.pressed = true
	shoulder.button_index = JOY_BUTTON_RIGHT_SHOULDER
	tree._gui_input(shoulder)
	check_equal(ManagerModel.rows(editor.draft["layers"])[1]["key"], "mods:Parent", "controller moves selected layer")
	await tree.get_tree().process_frame
	# Drag routes to the same operation; fixed bases carry no editable index.
	tree.drop_requested.emit({"source": 1}, 0, false)
	check_equal(ManagerModel.rows(editor.draft["layers"])[0]["key"], "mods:Parent", "drag signal preserves explicit order")
	await tree.get_tree().process_frame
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
	tree.deselect_all()
	tree.get_root().get_child(0).select(LoadOrderTree.COL_NAME)
	editor.remove_selected()
	check_equal(ManagerModel.rows(editor.draft["layers"]).size(), 1, "remove only selected layer")
	var play: Button = screen.get_node("%Play") as Button
	check(play.disabled, "unsaved order cannot launch old selected profile")
	var base: TreeItem = tree.get_root().get_child(1)
	base.select(LoadOrderTree.COL_NAME)
	editor.remove_selected()
	check_equal(ManagerModel.rows(editor.draft["layers"]).size(), 1, "fixed base cannot be removed")
	screen.free()
	_finish(model)


func test_player_order_saved_unchanged_on_11_without_invented_checks() -> void:
	_disable_check()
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
	check(not model.can_play(), "1.1 player profile is never marked service checked")
	check(model.can_request_play(), "1.1 player profile can request explicit confirmation")
	_finish(model)


func test_recorded_check_warnings_require_explicit_acceptance_and_service_recheck() -> void:
	_enable_check()
	var profile: Dictionary = _player_profile()
	_draft_profile(profile)
	_check_response(20, "warning")
	_check_response(21, "accepted")
	var plan: Array[Dictionary] = []
	var layers: Array[Dictionary] = [{"key": "mods:Parent"}, {"key": "mods:Leaf"}]
	_add(plan, "chain.check", {"layers": layers, "accepted_warnings": []}, 20)
	_add(plan, "chain.check", {"layers": layers, "accepted_warnings": ["EAWR-MODS-0019"]}, 21)
	_add(plan, "profile.save", {"profile": profile}, 5)
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	_add(plan, "chain.check", {"layers": layers, "accepted_warnings": ["EAWR-MODS-0019"]}, 21)
	var model: ManagerModel = _open(plan, true, false, 4, _chain_bootstrap())
	model.save_order(profile)
	_pump(model)
	check(not model.can_play(), "service veto prevents Play")
	check_equal(model.selected.get("order_source"), "chain", "warning did not save draft")
	check(not model.banner.contains("EAWR-MODS"), "service code hidden")
	check_contains(model.problem_copy, "EAWR-MODS-0019", "copy retains code")
	check_contains(model.banner, "declared order requires Leaf above Parent", "service message uses names")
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
	screen.menus.trigger(TopMenus.BROWSE_WORKSHOP)
	check_equal(opened, PackedStringArray(["steam://url/CommunityFilePage/3229239424", "steam://url/SteamWorkshopPage/32470"]), "only exact W1 links opened")
	_pump(model)
	check_equal(model.client.pending_count(), 0, "returning from Steam sends no requests")
	tree.deselect_all()
	tree.get_root().get_child(0).select(LoadOrderTree.COL_NAME)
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
	gate.read(_check_result("warning"))
	gate.accept()
	var different: Dictionary = _player_profile()
	different["layers"] = []
	check_equal(gate.params(different)["accepted_warnings"], [], "edited order loses acceptance")


func test_missing_parent_diagnostic_cannot_be_accepted_or_saved() -> void:
	for case_name: String in ["missing", "unknown"]:
		_draft_responses.clear()
		_enable_check()
		var profile: Dictionary = _player_profile()
		profile["layers"] = [{"key": "mods:Leaf" if case_name == "missing" else "mods:Unknown"}]
		_check_response(20, case_name)
		var plan: Array[Dictionary] = []
		_add(plan, "chain.check", {"layers": profile["layers"], "accepted_warnings": []}, 20)
		var model: ManagerModel = _open(plan, true, false, 4, _chain_bootstrap())
		model.save_order(profile)
		_pump(model)
		check_contains(model.banner, "required mod is", "diagnostic comes from service")
		check_contains(model.problem_copy, "EAWR-MODS-0003", "copy retains diagnostic")
		check(not model.can_request_play(), "diagnostic blocks Play")
		check(not model.order_check.can_accept(), "diagnostic cannot be accepted")
		model.accept_order_warnings()
		check_equal(model.client.pending_count(), 0, "acceptance does not send or save")
		check_equal(model.selected.get("order_source"), "chain", "diagnostic prevented save")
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
	check_contains(model.problem_copy, "EAWR-MODS-SVC-0005", "error code retained in the Copy text")
	check_contains(model.banner, "Invalid order", "the service message is shown")
	_finish(model)


func test_revert_revalidates_saved_profile_after_draft_veto() -> void:
	_enable_check()
	_check_response(20, "warning")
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


func test_builtin_row_switch_and_old_service() -> void:
	# Use untouched responses from the service recording for hello, profile.load and toggle.
	for line: String in FileAccess.get_file_as_string("res://tests/transcripts/model_methods_1_8.jsonl").split("\n", false):
		var entry: Dictionary = ManagerModel.object(JSON.parse_string(line))
		var message: Dictionary = ManagerModel.object(entry.get("msg"))
		if entry.get("dir") == "s2c" and int(str(message.get("id", -1))) in [1, 7, 16]:
			_draft_responses[int(str(message["id"]))] = message
	var hello_result: Dictionary = ManagerModel.object(_draft_responses[1]["result"])
	var capabilities: Array = ["game.find", "mods.discover", "profile.list", "profile.load", "profile.save", "profile.delete", "chain.resolve", "chain.check", "shutdown"]
	capabilities.append("settings.set_builtin_layer")
	hello_result["capabilities"] = capabilities
	_draft_protocol = "1.8"
	_draft_responses[42] = {"id": 42, "result": {"key": "builtin:revised"}}
	_draft_responses[41] = {"id": 41, "error": {"code": "EAWR-MODS-SVC-0001", "message": "write failed"}}
	var plan: Array[Dictionary] = []
	_add(plan, "settings.set_builtin_layer", {"key": "builtin:revised", "enabled": false}, 16)
	_add(plan, "settings.set_builtin_layer", {"key": "builtin:revised", "enabled": true}, 41)
	_add(plan, "settings.set_builtin_layer", {"key": "builtin:revised", "enabled": true}, 42)
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	var row: TreeItem = tree.get_root().get_child(tree.get_root().get_child_count() - 3)
	check_equal(row.get_text(LoadOrderTree.COL_NAME).trim_suffix(" ⚠"), "Revised", "built-in row precedes fixed bases")
	check_contains(row.get_tooltip_text(LoadOrderTree.COL_NAME), "Revised data folder is missing", "missing note shown")
	check(row.is_checked(1) and row.is_editable(1), "built-in enabled switch")
	row.select(LoadOrderTree.COL_NAME)
	editor._selection_changed()
	check((screen.get_node("%RemoveLayer") as Button).disabled, "built-in cannot be removed")
	check((screen.get_node("%RenameLayer") as Button).disabled, "built-in cannot be renamed")
	check((screen.get_node("%MoveUp") as Button).disabled, "built-in cannot be reordered")
	check(not editor._available.any(func(record: Dictionary) -> bool: return record.get("key") == "builtin:revised"), "built-in is not addable")
	check_equal(row.get_tooltip_text(1), "Applies on the next game start", "switch explains timing")
	model.game_profile = "another-profile"
	editor.render()
	row = tree.get_root().get_child(tree.get_root().get_child_count() - 3)
	check(not row.is_editable(1), "switch locked while any game starts or runs")
	row.set_checked(1, false)
	editor._toggle_row(row)
	check_equal(editor._builtin_request, -1, "running game blocks switch request")
	model.game_profile = ""
	editor.render()
	row = tree.get_root().get_child(tree.get_root().get_child_count() - 3)
	editor._tree.locked = true
	row.set_checked(1, false)
	editor._toggle_row(row)
	check_equal(editor._builtin_request, -1, "locked tree ignores checkbox action")
	editor._tree.locked = false
	editor._toggle_row(row)
	check(tree.get_root().get_child(tree.get_root().get_child_count() - 3).is_checked(1) == false, "pending switch holds requested value")
	_pump(model)
	check(not editor.dirty, "switch does not dirty order")
	check(not tree.get_root().get_child(tree.get_root().get_child_count() - 3).is_checked(1), "service result updates switch")
	row = tree.get_root().get_child(tree.get_root().get_child_count() - 3)
	row.set_checked(1, true)
	editor._toggle_row(row)
	_pump(model)
	check(not tree.get_root().get_child(tree.get_root().get_child_count() - 3).is_checked(1), "failure restores service state")
	check_contains(model.banner, "write failed", "toggle failure is visible")
	check(not editor.dirty, "failed switch does not dirty order")
	row = tree.get_root().get_child(tree.get_root().get_child_count() - 3)
	row.set_checked(1, true)
	editor._toggle_row(row)
	_pump(model)
	check(not tree.get_root().get_child(tree.get_root().get_child_count() - 3).is_checked(1), "invalid result preserves confirmed state")
	check_contains(model.banner, "Invalid response", "missing enabled is an error")
	screen.free()
	_finish(model)


func test_old_service_hides_builtin_row() -> void:
	var loaded: Dictionary = _response(7)
	var result: Dictionary = ManagerModel.object(loaded["result"])
	var service_rows: Array[Dictionary] = ManagerModel.rows(result.get("rows"))
	service_rows.append({"key": "builtin:revised", "kind": "builtin", "name": "Revised"})
	result["rows"] = service_rows
	_draft_responses[7] = loaded
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	for index: int in tree.get_root().get_child_count():
		check(tree.get_root().get_child(index).get_text(LoadOrderTree.COL_NAME) != "Revised", "old service hides row")
	screen.free()
	_finish(model)

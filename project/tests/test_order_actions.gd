extends OrderTestCase
## Product decisions for 1.1 unchecked Play and unsaved navigation with recorded 1.2 checks.


func test_unchecked_play_requires_confirmation_and_cancel_does_not_arm_save() -> void:
	_disable_check()
	var profile: Dictionary = _player_profile()
	_draft_profile(profile)
	var plan: Array[Dictionary] = []
	_add(plan, "profile.save", {"profile": profile}, 5)
	_player_reload(plan)
	_add(plan, "profile.save", {"profile": profile}, 5)
	var model: ManagerModel = _open(plan, true, false, 4, _player_bootstrap(profile))
	var settings_path: String = "user://test-order-actions-settings.json"
	DirAccess.remove_absolute(settings_path)
	model.names = LayerNames.new(settings_path)
	check(model.names.set_check_mods_before_playing(true), "check before play switched on (default is off)")
	var screen: ManagerScreen = _screen(model)
	var played: Array[Dictionary] = []
	model.play_requested.connect(func(saved: Dictionary, _root: String) -> void: played.append(saved))
	check(not model.can_play() and not model.selected_launchable, "unchecked never masquerades as service approval")
	var profiles: ItemList = screen.get_node("%Profiles") as ItemList
	check_contains(profiles.get_item_text(1), "order not checked", "profile row labels unchecked state")
	var play: Button = screen.get_node("%Play") as Button
	check(not play.disabled, "unchecked Play can request confirmation")
	play.pressed.emit()
	var confirm: ConfirmationDialog = screen.get_node("%UncheckedOrderDialog") as ConfirmationDialog
	check(confirm.visible, "unchecked launch shows confirmation")
	check_equal(model.client.pending_count(), 0, "no save before confirmation")
	check(played.is_empty(), "no launch before confirmation")
	confirm.canceled.emit()
	confirm.hide()
	model.save_launch(0, false, true)
	_pump(model)
	check(played.is_empty(), "Cancel cannot arm an unrelated save")
	play.pressed.emit()
	confirm.confirmed.emit()
	confirm.hide()
	_pump(model)
	check_equal(played.size(), 1, "confirmed attempt launches exactly once after save")
	check(not model.selected_launchable, "confirmation did not claim a dependency check")
	screen.free()
	_finish(model)


func test_vetoed_play_cannot_launch_on_rename_or_warning_acceptance() -> void:
	for action: String in ["rename", "accept"]:
		_draft_responses.clear()
		_enable_check()
		var initial: Dictionary = _player_profile()
		var saved: Dictionary = initial.duplicate(true)
		if action == "rename":
			saved["name"] = "Edited"
		_draft_profile(saved)
		_check_response(20, "warning")
		_check_response(21, "accepted")
		var accepted: Array = ["EAWR-MODS-0019"] if action == "accept" else []
		var plan: Array[Dictionary] = []
		_add(plan, "chain.check", _check_params(), 20)
		_add(plan, "chain.check", _check_params(accepted), 21)
		_add(plan, "profile.save", {"profile": saved}, 5)
		_player_reload(plan)
		_add(plan, "chain.check", _check_params(accepted), 21)
		var boot: Array[Dictionary] = _player_bootstrap(initial)
		_check_response(22, "clean")
		_add(boot, "chain.check", _check_params(), 22)
		var model: ManagerModel = _open(plan, true, false, 4, boot)
		var played: Array[Dictionary] = []
		model.play_requested.connect(func(profile: Dictionary, _root: String) -> void: played.append(profile))
		model.save_launch(0, true, true)
		_pump(model)
		check(not model.can_play(), "service veto blocks attempted launch")
		if action == "rename":
			model.rename_profile("Edited")
		else:
			model.accept_order_warnings()
		_pump(model)
		check(played.is_empty(), "veto cannot arm later " + action)
		_finish(model)


## The recorded chain (leaf first) with the mod the test adds, the parent, in front: a new mod goes to the bottom of
## the list, the first place of the stored order.
func _new_mod_first() -> Array[Dictionary]:
	var layers: Array[Dictionary] = ManagerModel.rows(_result(4)["layers"]).duplicate()
	layers.reverse()
	return layers


func test_profile_switch_asks_save_discard_cancel() -> void:
	for choice: String in ["Save", "Discard", "Cancel"]:
		_draft_responses.clear()
		_disable_check()
		var saved: Dictionary = _profile()
		saved["layers"] = _new_mod_first()
		saved["order_source"] = "player"
		if choice == "Save":
			_draft_profile(saved)
		var other: Dictionary = _profile()
		other["id"] = "other"
		other["name"] = "Other"
		other["order_source"] = "chain"
		other["layers"] = [ManagerModel.rows(_result(4)["layers"])[0]]
		_draft_responses[31] = {"id": 31, "result": {"profile": other, "status": "ok", "rows": _result(7)["rows"]}}
		_draft_responses[6] = {"id": 6, "result": {"profiles": [{"id": "fixture", "name": "Fixture", "status": "ok"},
			{"id": "other", "name": "Other", "status": "ok"}], "next_cursor": null}}
		var plan: Array[Dictionary] = []
		if choice == "Save":
			_add(plan, "profile.save", {"profile": saved}, 5)
			_player_reload(plan)
		elif choice == "Discard":
			_add(plan, "profile.load", {"id": "fixture"}, 7)
			_add(plan, "chain.resolve", _resolve_params(), 4)
		if choice != "Cancel":
			_add(plan, "profile.load", {"id": "other"}, 31)
			_add(plan, "chain.resolve", _resolve_params(), 4)
		var model: ManagerModel = _open(plan, true, false, 4, _chain_bootstrap())
		var screen: ManagerScreen = _screen(model)
		var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
		editor.add_layer(model.records[1])
		var profiles: ItemList = screen.get_node("%Profiles") as ItemList
		profiles.item_selected.emit(2)
		var dialog: ConfirmationDialog = screen.get_node("%UnsavedOrderDialog") as ConfirmationDialog
		check(dialog.visible and editor.dirty, "unsaved profile switch is guarded")
		check_equal(model.selected["id"], "fixture", "switch waits for decision")
		match choice:
			"Save": dialog.confirmed.emit()
			"Discard": dialog.custom_action.emit("discard")
			"Cancel": dialog.canceled.emit()
		dialog.hide()
		_pump(model)
		check_equal(model.selected["id"], "fixture" if choice == "Cancel" else "other", "decision controls navigation")
		check_equal(editor.dirty, choice == "Cancel", "Cancel preserves edits")
		screen.free()
		_finish(model)


func test_other_profile_actions_guard_unsaved_order() -> void:
	for name: String in ["Refresh", TopMenus.NEW_COPY, TopMenus.RENAME, TopMenus.NEW_PROFILE, TopMenus.DELETE]:
		var model: ManagerModel = _open([], true)
		var screen: ManagerScreen = _screen(model)
		var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
		editor.add_layer(model.records[1])
		if name == "Refresh":
			(screen.get_node("%Refresh") as Button).pressed.emit()
		else:
			screen.menus.trigger(name)
		var dialog: ConfirmationDialog = screen.get_node("%UnsavedOrderDialog") as ConfirmationDialog
		check(dialog.visible, name + " asks before replacing a draft")
		dialog.canceled.emit()
		dialog.hide()
		check(editor.dirty, "Cancel preserves draft for " + name)
		screen.free()
		_finish(model)


func test_vetoed_guard_save_keeps_draft_and_cancels_pending_refresh() -> void:
	_enable_check()
	var saved: Dictionary = _profile()
	saved["layers"] = _new_mod_first()
	saved["order_source"] = "player"
	_draft_profile(saved)
	_check_response(20, "warning")
	_check_response(21, "accepted")
	var keys: Array[Dictionary] = [{"key": "mods:Parent"}, {"key": "mods:Leaf"}]
	var plan: Array[Dictionary] = []
	_add(plan, "chain.check", {"layers": keys, "accepted_warnings": []}, 20)
	_add(plan, "chain.check", {"layers": keys, "accepted_warnings": ["EAWR-MODS-0019"]}, 21)
	_add(plan, "profile.save", {"profile": saved}, 5)
	_player_reload(plan)
	_add(plan, "chain.check", {"layers": keys, "accepted_warnings": ["EAWR-MODS-0019"]}, 21)
	var model: ManagerModel = _open(plan, true, false, 4, _chain_bootstrap())
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(model.records[1])
	var refresh: Button = screen.get_node("%Refresh") as Button
	refresh.pressed.emit()
	var dialog: ConfirmationDialog = screen.get_node("%UnsavedOrderDialog") as ConfirmationDialog
	dialog.confirmed.emit()
	dialog.hide()
	_pump(model)
	check(editor.dirty, "rejected save retains editable draft")
	model.accept_order_warnings()
	_pump(model)
	check(not editor.dirty, "explicit acceptance can save the draft")
	check_equal(model.records.size(), 2, "no pending Refresh ran after later acceptance")
	screen.free()
	_finish(model)


func test_open_mod_folder_handles_missing_and_installed_rows() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var opened: Array[String] = []
	editor.shell_open = func(path: String) -> int:
		opened.append(path)
		return ERR_CANT_OPEN if path == "<fixture>/error" else OK
	check_equal(editor.extras.menu.get_item_text(1), "Open mod folder", "folder action has a clear label")
	editor.add_layer({"key": "workshop:123", "root": ""})
	editor.extras._context_action(1)
	check(opened.is_empty(), "missing folder never reaches the shell")
	check_equal(model.banner, "This mod is not installed: there is no folder to open.", "missing folder explains why it cannot open")
	check(not editor.workshop_url().is_empty(), "missing Workshop item retains its page action")
	for record: Dictionary in [{"key": "workshop:456", "root": "<fixture>/workshop"}, {"key": "mods:Local", "root": "<fixture>/local"}, {"key": "mods:Error", "root": "<fixture>/error"}]:
		editor.add_layer(record)
		editor.extras._context_action(1)
	check_equal(opened, ["<fixture>/workshop", "<fixture>/local", "<fixture>/error"], "installed roots reach the shell")
	check_contains(model.banner, "Could not open the mod folder", "shell errors remain visible")
	screen.free()
	_finish(model)


func test_open_mod_folder_is_disabled_with_a_reason_for_a_missing_mod() -> void:
	# #68: no folder, no entry; the tooltip says why. An installed mod's entry is on and opens its folder.
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var opened: Array[String] = []
	editor.shell_open = func(path: String) -> int:
		opened.append(path)
		return OK
	editor.add_layer({"key": "workshop:123", "root": ""})
	editor.extras.popup(Vector2.ZERO)
	check(editor.extras.menu.is_item_disabled(1), "missing mod: Open mod folder is disabled")
	check_equal(editor.extras.menu.get_item_tooltip(1), "This mod is not installed: there is no folder to open", "with the reason")
	check(not editor.extras.menu.is_item_disabled(2), "its Workshop page stays available")
	editor.extras.menu.hide()
	editor.add_layer({"key": "mods:Local", "root": "<fixture>/local"})
	editor.extras.popup(Vector2.ZERO)
	check(not editor.extras.menu.is_item_disabled(1), "installed mod: Open mod folder is enabled")
	check_equal(editor.extras.menu.get_item_tooltip(1), "", "and carries no reason")
	editor.extras.menu.hide()
	editor.extras.menu.id_pressed.emit(1)
	check_equal(opened, ["<fixture>/local"], "the entry opens the installed mod's folder")
	screen.free()
	_finish(model)


func test_a_running_game_leaves_the_menu_entries_that_change_nothing() -> void:
	# The entries that only open things stay on and work; the ones that write the profile stay off.
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var opened: Array[String] = []
	editor.shell_open = func(path: String) -> int:
		opened.append(path)
		return OK
	(editor.get_node("%SeparatorLabel") as LineEdit).text = "Group"
	editor.add_separator()
	editor.add_layer({"key": "workshop:456", "root": "<fixture>/workshop"})
	model.game_profile = str(model.selected.get("id", ""))
	screen.render()
	check(editor.is_locked(), "the running profile is locked")
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers")).duplicate(true)
	var menu: PopupMenu = editor.extras.menu
	editor.extras.popup(Vector2.ZERO)
	check(menu.is_item_disabled(0), "Rename display name is off")
	check(not menu.is_item_disabled(1), "Open mod folder is on")
	check(not menu.is_item_disabled(2), "Open Workshop page is on")
	check(menu.is_item_disabled(3), "Remove from profile is off")
	menu.hide()
	for id: int in 4:
		menu.id_pressed.emit(id)
	check_equal(opened, ["<fixture>/workshop", "steam://url/CommunityFilePage/456"], "folder and Workshop page open")
	check(not (screen.get_node("%LayerNameDialog") as ConfirmationDialog).visible, "no rename dialog")
	check_equal(ManagerState.rows(editor.draft.get("layers")), layers, "the order is unchanged")
	var tree: LoadOrderTree = editor.get_node("%Layers") as LoadOrderTree
	var heading: TreeItem = tree.get_root().get_first_child()
	while heading != null and not heading.get_metadata(0) is Dictionary:
		heading = heading.get_next()
	tree.deselect_all()
	heading.select(0)
	editor.extras.popup(Vector2.ZERO)
	check(menu.is_item_disabled(4), "Collapse / expand separator is off: it saves the list state of the running profile")
	menu.hide()
	menu.id_pressed.emit(4)
	check(not editor.extras.collapsed.values().has(true), "the group does not collapse")
	screen.free()
	_finish(model)


func test_workshop_rejects_bad_ids_without_opening_shell() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var opened: Array[String] = []
	editor.shell_open = func(url: String) -> int:
		opened.append(url)
		return OK
	for key: String in ["workshop:", "workshop:12 3", "workshop:../x", "workshop:-1", "workshop:123?x", "mods:123"]:
		editor.add_layer({"key": key, "root": "<fixture>/item"})
		check(editor.workshop_url().is_empty(), "bad id rejected: " + key)
		editor.open_workshop()
	check(opened.is_empty(), "bad ids never reach OS shell")
	screen.free()
	_finish(model)


func test_drag_drop_index_math_for_both_directions_and_row_halves() -> void:
	var cases: Array[Dictionary] = [
		{"source": 0, "target": 2, "below": false, "order": ["B", "A", "C", "D"]},
		{"source": 0, "target": 2, "below": true, "order": ["B", "C", "A", "D"]},
		{"source": 3, "target": 1, "below": false, "order": ["A", "D", "B", "C"]},
		{"source": 3, "target": 1, "below": true, "order": ["A", "B", "D", "C"]},
		{"source": 0, "target": 3, "below": true, "order": ["B", "C", "D", "A"]},
		{"source": 3, "target": 0, "below": false, "order": ["D", "A", "B", "C"]},
		{"source": 1, "target": 1, "below": false, "order": ["A", "B", "C", "D"]},
		{"source": 1, "target": 1, "below": true, "order": ["A", "B", "C", "D"]}]
	for example: Dictionary in cases:
		var source: int = int(str(example["source"]))
		var target: int = int(str(example["target"]))
		var below: bool = example["below"]
		var entries: Array[Dictionary] = OrderGroups.items(4, [])
		var block: PackedInt32Array = PackedInt32Array([source])
		var position: int = OrderGroups.drop_position(entries, block, target, below, {})
		var layers: Array[Dictionary] = [{"key": "A"}, {"key": "B"}, {"key": "C"}, {"key": "D"}]
		var order: Array[String] = []
		for layer: Dictionary in ManagerState.rows(OrderGroups.build(layers, ModlistFormat.move(entries, block, position))["layers"]):
			order.append(str(layer["key"]))
		check_equal(Array(order), example["order"], "drag destination preserves priority order")


func _player_bootstrap(profile: Dictionary) -> Array[Dictionary]:
	_draft_responses[30] = {"id": 30, "result": {"profile": profile, "rows": _result(7)["rows"], "status": "ok"}}
	var boot: Array[Dictionary] = []
	_discovery(boot)
	_add(boot, "profile.list", {}, 6)
	_add(boot, "profile.load", {"id": "fixture"}, 30)
	return boot


func _player_reload(plan: Array[Dictionary]) -> void:
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "fixture"}, 7)


static func _check_params(accepted: Array = []) -> Dictionary:
	return {"layers": [{"key": "mods:Parent"}, {"key": "mods:Leaf"}], "accepted_warnings": accepted}

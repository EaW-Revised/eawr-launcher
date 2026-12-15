extends ManagerTestCase
## The Add from zip button, result line and "Add to this profile" on the manager screen.


func _controller(screen: ManagerScreen) -> ZipImportController:
	return screen.get_node("ZipImport") as ZipImportController


## The recorded discovery (both pages in one) plus a record for the mod the zip added, as a rescan after the add lists it.
func _discovered_with_added(name: String, folder: String) -> void:
	var records: Array = []
	records.append_array(ManagerModel.rows(_result(3).get("records")))
	records.append_array(ManagerModel.rows(_result(15).get("records")))
	records.append({"key": "mods:" + name, "kind": "mods-folder", "name": name, "alias": null, "root": folder, "has_data": true,
		"metadata": {"launch_script_hints": []}, "role": "unknown", "state": "installed", "warnings": [],
		"fingerprint": {"acf_manifest": "", "time_updated": 0, "acf_size": 0, "tree": "", "tree_files": 0, "tree_capped": false}})
	_draft_responses[40] = {"id": 40, "result": {"records": records, "next_cursor": null, "warnings": []}}


## What the launcher sends after a zip was added while the order is unsaved: the service rescans, the saved profile is
## loaded and checked again. The unsaved order stays.
func _rescan_plan(name: String, folder: String) -> Array[Dictionary]:
	_discovered_with_added(name, folder)
	var plan: Array[Dictionary] = []
	_add(plan, "mods.discover", {"walk_trees": false}, 40)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	_add(plan, "chain.resolve", _resolve_params(), 4)
	return plan


func test_button_needs_a_game_and_the_result_line_adds_to_the_profile() -> void:
	var base: String = ProjectSettings.globalize_path("user://zip-import-ui-test")
	UpdateStore.remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	var plan: Array[Dictionary] = _rescan_plan("Leaf Two", base.path_join("game/corruption/Mods/Leaf Two"))
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var controller: ZipImportController = _controller(screen)
	model.game = {"root": base.path_join("game")}
	controller.sync()
	check(not screen.menus.is_disabled(TopMenus.ADD_ZIP), "Workshop menu entry is on with a game and an idle launcher")
	check(not controller.bar_button.disabled, "bar button is on with a game and an idle launcher")
	check(controller.bar_button.pressed.is_connected(controller.request), "bar button uses the existing request")
	model.busy = true
	controller.sync()
	check(controller.bar_button.disabled, "bar button is disabled while the launcher is busy")
	model.busy = false
	model.game = {}
	controller.sync()
	check(screen.menus.is_disabled(TopMenus.ADD_ZIP), "entry is off without a game")
	check(controller.bar_button.disabled, "bar button is off without a game")
	check_contains(controller.unavailable_reason(), "game", "the reason says why")
	model.game = {"root": base.path_join("game")}
	controller.sync()
	var zip: String = base.path_join("Leaf Two.zip")
	ZipFixture.write(zip, [{"name": "Data/a.xml", "data": "x"}])
	controller.open_zip(zip)
	check(controller.bar_button.disabled, "bar button is disabled while importing")
	controller.wait_for_finish()
	check(controller.result_line.visible, "result line shown after the add")
	check_contains(controller.result_label.text, "Leaf Two", "result line names the mod")
	check_contains(controller.result_label.text, "Mods", "result line says where it went")
	var windows: bool = OS.get_name() == "Windows"
	var separator: String = String.chr(92) if windows else "/"
	var full: String = base.path_join("game/corruption/Mods/Leaf Two")
	check_contains(controller.path_link.text, separator.join(["…", "Corruption", "Mods", "Leaf Two"]), "result uses the short path")
	check_equal(controller.result_label.tooltip_text, full.replace("/", "\\") if windows else full, "tooltip holds the full path")
	check(DirAccess.dir_exists_absolute(base.path_join("game/corruption/Mods/Leaf Two/Data")), "mod unpacked into the game's Mods folder")
	_pump(model)
	var layers: Array[Dictionary] = ManagerModel.rows((screen.get_node("%LoadOrder") as LoadOrderEditor).draft.get("layers"))
	check_equal(str(layers[0].get("key")), "mods:Leaf Two", "added at the bottom of the order being edited (stored first)")
	check(_has_record(model, "mods:Leaf Two"), "the rescan lists the new mod")
	check((screen.get_node("%LoadOrder") as LoadOrderEditor).rows_view.missing.is_empty(), "the newly installed mod is not shown as missing")
	check_equal(controller.path_link.tooltip_text, controller.result_label.tooltip_text, "link has the full path tooltip")
	var opened: Array[String] = []
	controller.shell_open = func(path: String) -> void: opened.append(path)
	controller.path_link.pressed.emit()
	check_equal(opened.size(), 1, "path link opens the folder")
	controller.open_zip(base.path_join("nothing.zip"))
	check(not controller.result_line.visible, "a failed add hides the result line")
	check_contains(model.banner, "nothing.zip", "failure names the zip")
	screen.free()
	_finish(model)
	UpdateStore.remove_tree(base)


func test_completion_respects_profile_and_clash_choice() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var controller: ZipImportController = _controller(screen)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	controller._plan = {"title": "Leaf"}
	editor.dirty = true
	model.workshop_watch._refreshing = true # a rescan is already running: none is started by these synthetic completions (own test below)
	controller._mode = ZipModImport.KEEP_BOTH
	controller._complete({"ok": true, "name": "Leaf 2", "path": "user://game/Corruption/Mods/Leaf 2"})
	var layers: Array[Dictionary] = ManagerModel.rows(editor.draft.get("layers"))
	check_equal(str(layers[0].get("key")), "mods:Leaf 2", "Keep both adds the new copy")
	check_equal(layers[0].get("enabled", true), true, "Keep both enables the new copy")
	layers[0]["enabled"] = false
	editor.draft["layers"] = layers
	controller._complete({"ok": true, "name": "Leaf 2", "path": "user://game/Corruption/Mods/Leaf 2"})
	layers = ManagerModel.rows(editor.draft.get("layers"))
	check_equal(layers[0].get("enabled"), true, "a previously unchecked matching row is ticked")
	layers[0]["enabled"] = false
	editor.draft["layers"] = layers
	var after_copy: Array[Dictionary] = layers.duplicate(true)
	controller._mode = ZipModImport.REPLACE
	controller._complete({"ok": true, "name": "Leaf 2", "path": "user://game/Corruption/Mods/Leaf 2"})
	check_equal(editor.draft.get("layers"), after_copy, "Replace preserves the existing tick state")
	model.selected = {}
	controller._mode = ""
	controller._complete({"ok": true, "name": "Leaf", "path": "user://game/Corruption/Mods/Leaf"})
	check_equal(ManagerModel.rows(editor.draft.get("layers")).size(), 0, "no active profile leaves no order")
	model.workshop_watch._refreshing = false
	screen.free()
	_finish(model)


func _has_record(model: ManagerModel, key: String) -> bool:
	for record: Dictionary in model.records:
		if str(record.get("key", "")) == key:
			return true
	return false


## Issue 216: Add from zip with an unsaved order. The service keeps the catalog of its last scan, so without a rescan its
## order check called the added mod itself "not installed" (the zip needs no other mod at all). The rescan runs, lists the
## mod, keeps the unsaved order, and the saved profile is checked again.
func test_zip_added_while_the_order_is_unsaved_is_rescanned_and_keeps_the_order() -> void:
	var folder: String = "user://game/Corruption/Mods/Patch Four"
	var plan: Array[Dictionary] = _rescan_plan("Patch Four", folder)
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var controller: ZipImportController = _controller(screen)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	check(not _has_record(model, "mods:Patch Four"), "the first scan does not know the new folder")
	controller._plan = {"title": "Patch Four"}
	controller._mode = ""
	controller._complete({"ok": true, "name": "Patch Four", "path": folder})
	check(editor.dirty, "the order is unsaved")
	check(model.workshop_watch.rediscovering() or model.busy, "a rescan started although the order is unsaved")
	_pump(model)
	check(not model.busy, "the rescan finished")
	check(_has_record(model, "mods:Patch Four"), "the rescan lists the added mod")
	check_equal(str(ManagerModel.rows(editor.draft.get("layers"))[0].get("key")), "mods:Patch Four", "the unsaved order keeps the added mod")
	check(editor.dirty, "still unsaved")
	check(model.order_check.diagnostics.is_empty(), "no required-mod diagnostic is left")
	check(model.selected_launchable, "the profile is not marked as missing a mod")
	screen.free()
	_finish(model)

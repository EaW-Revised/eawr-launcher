extends ManagerTestCase
## The Add from zip button, result line and "Add to this profile" on the manager screen.


func _controller(screen: ManagerScreen) -> ZipImportController:
	return screen.get_node("ZipImport") as ZipImportController


func test_button_needs_a_game_and_the_result_line_adds_to_the_profile() -> void:
	var base: String = ProjectSettings.globalize_path("user://zip-import-ui-test")
	UpdateStore.remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	var plan: Array[Dictionary] = []
	_searched(plan)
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
	check(not controller.result_line.visible, "nothing joins the order before the service has searched the Mods folder again")
	check_contains(controller.unavailable_reason(), "unpacked", "no second zip meanwhile")
	_pump(model)
	check(controller.result_line.visible, "result line shown after the add")
	check_contains(controller.result_label.text, "Leaf Two", "result line names the mod")
	check_contains(controller.result_label.text, "Mods", "result line says where it went")
	var windows: bool = OS.get_name() == "Windows"
	var separator: String = String.chr(92) if windows else "/"
	var full: String = base.path_join("game/corruption/Mods/Leaf Two")
	check_contains(controller.path_link.text, separator.join(["…", "corruption", "Mods", "Leaf Two"]), "result uses the short path")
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
	controller._show_added({"ok": true, "name": "Leaf 2", "path": "user://game/Corruption/Mods/Leaf 2"})
	var layers: Array[Dictionary] = ManagerModel.rows(editor.draft.get("layers"))
	check_equal(str(layers[0].get("key")), "mods:Leaf 2", "Keep both adds the new copy")
	check_equal(layers[0].get("enabled", true), true, "Keep both enables the new copy")
	layers[0]["enabled"] = false
	editor.draft["layers"] = layers
	controller._show_added({"ok": true, "name": "Leaf 2", "path": "user://game/Corruption/Mods/Leaf 2"})
	layers = ManagerModel.rows(editor.draft.get("layers"))
	check_equal(layers[0].get("enabled"), true, "a previously unchecked matching row is ticked")
	layers[0]["enabled"] = false
	editor.draft["layers"] = layers
	var after_copy: Array[Dictionary] = layers.duplicate(true)
	controller._mode = ZipModImport.REPLACE
	controller._show_added({"ok": true, "name": "Leaf 2", "path": "user://game/Corruption/Mods/Leaf 2"})
	check_equal(editor.draft.get("layers"), after_copy, "Replace preserves the existing tick state")
	model.selected = {}
	controller._mode = ""
	controller._show_added({"ok": true, "name": "Leaf", "path": "user://game/Corruption/Mods/Leaf"})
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
	var plan: Array[Dictionary] = []
	_searched(plan, [{"key": "mods:Patch Four", "kind": "mods-folder", "name": "Patch Four", "alias": null, "root": folder,
		"has_data": true, "metadata": {"launch_script_hints": []}, "role": "unknown", "state": "installed", "warnings": [],
		"fingerprint": {"acf_manifest": "", "time_updated": 0, "acf_size": 0, "tree": "", "tree_files": 0, "tree_capped": false}}])
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var controller: ZipImportController = _controller(screen)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	check(not _has_record(model, "mods:Patch Four"), "the first scan does not know the new folder")
	controller._plan = {"title": "Patch Four"}
	controller._mode = ""
	controller._complete({"ok": true, "name": "Patch Four", "path": folder})
	check(model.workshop_watch.rediscovering() or model.busy, "a search started before the mod joins the order")
	_pump(model)
	check(not model.busy, "the search finished, and no second one was started")
	check(_has_record(model, "mods:Patch Four"), "the rescan lists the added mod")
	check_equal(str(ManagerModel.rows(editor.draft.get("layers"))[0].get("key")), "mods:Patch Four", "the unsaved order keeps the added mod")
	check(editor.dirty, "still unsaved")
	check(model.order_check.diagnostics.is_empty(), "no required-mod diagnostic is left")
	check(model.selected_launchable, "the profile is not marked as missing a mod")
	screen.free()
	_finish(model)


## An order with an unsaved edit: the search keeps it, and the mod joins the order with the service's own row.
func test_search_after_an_add_keeps_the_unsaved_edits() -> void:
	var base: String = ProjectSettings.globalize_path("user://zip-import-search-test")
	var found: Dictionary = {"key": "mods:New", "root": base.path_join("New"), "name": "Name from the service", "kind": "mods-folder", "state": "installed"}
	var plan: Array[Dictionary] = []
	_searched(plan, [found])
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var controller: ZipImportController = _controller(screen)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer({"key": "mods:Edit", "root": "/mods/edit"})
	controller._plan = {"title": "New"}
	controller._complete({"ok": true, "name": "New", "path": base.path_join("New")})
	_pump(model)
	var keys: Array = ManagerModel.rows(editor.draft.get("layers")).map(func(layer: Dictionary) -> String: return str(layer.get("key")))
	check(keys.slice(0, 2) == ["mods:New", "mods:Edit"], "the edit stays and the mod joins, stored first (the strongest place): %s" % [keys])
	check(editor.dirty, "still unsaved")
	var names: Array = model.records.filter(func(record: Dictionary) -> bool: return record.get("key") == "mods:New").map(func(record: Dictionary) -> String: return str(record.get("name")))
	check_equal(names, ["Name from the service"], "one row, the service's")
	screen.free()
	_finish(model)


## The guide saves as soon as the mod joins. The service refuses a mod it has not seen, so the search comes before the save.
func test_guide_zip_is_searched_for_before_the_save() -> void:
	var root: String = ProjectSettings.globalize_path("user://guide-zip-test").path_join("Archive")
	var plan: Array[Dictionary] = []
	_searched(plan, [{"key": "mods:Archive", "root": root, "name": "Archive", "kind": "mods-folder", "state": "installed"}])
	var model: ManagerModel = _open(plan, true)
	model.guide_profile_id = str(model.selected.get("id", ""))
	model.guide_step = 2
	model.first_run = true
	var screen: ManagerScreen = _screen(model)
	var importer: ZipImportController = screen.get_node("ZipImport") as ZipImportController
	var order: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	importer._plan = {"title": "Archive"}
	importer._complete({"ok": true, "name": "Archive", "path": root})
	check(not order.dirty and model.guide_step == 2, "nothing to save before the search is over")
	_pump(model)
	check(order.dirty and model.guide_step == 3, "then the mod joins and the guide goes on")
	check(not model.busy, "the save that follows is not held back")
	screen.free()
	_finish(model)


## GOG's Forces of Corruption folder is EAWX: the service names the Mods folder.
func test_mods_folder_comes_from_the_service() -> void:
	var model: ManagerModel = _open([], true)
	var root: String = model.game_root()
	check_equal(model.mods_dir(), root.path_join("corruption").path_join("Mods"), "a service that does not name it")
	model.game["mods_folder"] = root.path_join("EAWX").path_join("Mods").replace("/", "\\")
	check_equal(model.mods_dir(), ManualFolders.normalize(root.path_join("EAWX").path_join("Mods")), "the named folder, with forward slashes")
	_finish(model)

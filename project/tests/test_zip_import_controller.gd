extends ManagerTestCase
## The Add from zip button, result line and "Add to this profile" on the manager screen.


func _controller(screen: ManagerScreen) -> ZipImportController:
	return screen.get_node("ZipImport") as ZipImportController


func test_button_needs_a_game_and_the_result_line_adds_to_the_profile() -> void:
	var base: String = ProjectSettings.globalize_path("user://zip-import-ui-test")
	UpdateStore.remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	var plan: Array[Dictionary] = []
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
	check_contains(controller.path_link.text, separator.join(["…", "corruption", "Mods", "Leaf Two"]), "result uses the short path")
	check_equal(controller.result_label.tooltip_text, full.replace("/", "\\") if windows else full, "tooltip holds the full path")
	check(DirAccess.dir_exists_absolute(base.path_join("game/corruption/Mods/Leaf Two/Data")), "mod unpacked into the game's Mods folder")
	_pump(model)
	var layers: Array[Dictionary] = ManagerModel.rows((screen.get_node("%LoadOrder") as LoadOrderEditor).draft.get("layers"))
	check_equal(str(layers[layers.size() - 1].get("key")), "mods:Leaf Two", "added as the last layer of the order being edited")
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
	editor.dirty = true # avoid a service refresh during these synthetic completions
	controller._mode = ZipModImport.KEEP_BOTH
	controller._complete({"ok": true, "name": "Leaf 2", "path": "user://game/Corruption/Mods/Leaf 2"})
	var layers: Array[Dictionary] = ManagerModel.rows(editor.draft.get("layers"))
	check_equal(str(layers[layers.size() - 1].get("key")), "mods:Leaf 2", "Keep both adds the new copy")
	check_equal(layers[layers.size() - 1].get("enabled", true), true, "Keep both enables the new copy")
	layers[layers.size() - 1]["enabled"] = false
	editor.draft["layers"] = layers
	controller._complete({"ok": true, "name": "Leaf 2", "path": "user://game/Corruption/Mods/Leaf 2"})
	layers = ManagerModel.rows(editor.draft.get("layers"))
	check_equal(layers[layers.size() - 1].get("enabled"), true, "a previously unchecked matching row is ticked")
	layers[layers.size() - 1]["enabled"] = false
	editor.draft["layers"] = layers
	var after_copy: Array[Dictionary] = layers.duplicate(true)
	controller._mode = ZipModImport.REPLACE
	controller._complete({"ok": true, "name": "Leaf 2", "path": "user://game/Corruption/Mods/Leaf 2"})
	check_equal(editor.draft.get("layers"), after_copy, "Replace preserves the existing tick state")
	model.selected = {}
	controller._mode = ""
	controller._complete({"ok": true, "name": "Leaf", "path": "user://game/Corruption/Mods/Leaf"})
	check_equal(ManagerModel.rows(editor.draft.get("layers")).size(), 0, "no active profile leaves no order")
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

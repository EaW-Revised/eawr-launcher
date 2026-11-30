extends ManagerTestCase
## The Add from zip button, result line and "Add to this profile" on the manager screen.


func _controller(screen: ManagerScreen) -> ZipImportController:
	return screen.get_node("ZipImport") as ZipImportController


func test_button_needs_a_game_and_the_result_line_adds_to_the_profile() -> void:
	var base: String = ProjectSettings.globalize_path("user://zip-import-ui-test")
	UpdateStore.remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	var plan: Array[Dictionary] = []
	_discovery(plan)
	_list_load(plan)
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
	check(DirAccess.dir_exists_absolute(base.path_join("game/corruption/Mods/Leaf Two/Data")), "mod unpacked into the game's Mods folder")
	_pump(model)
	controller.add_to_profile()
	var layers: Array[Dictionary] = ManagerModel.rows((screen.get_node("%LoadOrder") as LoadOrderEditor).draft.get("layers"))
	check_equal(str(layers[layers.size() - 1].get("key")), "mods:Leaf Two", "added as the last layer of the order being edited")
	check(controller.add_button.disabled, "Add to this profile is used up")
	controller.open_zip(base.path_join("nothing.zip"))
	check(not controller.result_line.visible, "a failed add hides the result line")
	check_contains(model.banner, "nothing.zip", "failure names the zip")
	screen.free()
	_finish(model)
	UpdateStore.remove_tree(base)

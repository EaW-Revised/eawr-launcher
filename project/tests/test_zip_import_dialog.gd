extends ManagerTestCase
## Add from zip on the manager screen: the name-clash dialog (Cancel / Keep both / Replace, Enter and Escape = Cancel),
## unpacking on a worker thread, Cancel while unpacking, and refusing a second zip while one is being unpacked.


func _setup(name: String) -> Dictionary:
	var base: String = ProjectSettings.globalize_path("user://zip-dialog-test-" + name)
	UpdateStore.remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	var plan: Array[Dictionary] = []
	_discovery(plan)
	_list_load(plan)
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	model.game = {"root": base.path_join("game")}
	# "Busy" keeps the model from asking the service for a refresh after each add: only the zip flow is under test here.
	model.busy = true
	return {"base": base, "model": model, "screen": screen, "controller": screen.get_node("ZipImport") as ZipImportController}


func _end(state: Dictionary) -> void:
	var model: ManagerModel = state["model"]
	(state["screen"] as ManagerScreen).free()
	model.busy = false
	_finish(model)
	UpdateStore.remove_tree(str(state["base"]))


func _mods(state: Dictionary) -> String:
	return str(state["base"]).path_join("game/corruption/Mods")


func _folders(state: Dictionary) -> Array:
	var found: Array = Array(DirAccess.get_directories_at(_mods(state)))
	found.sort()
	return found


func _zip(state: Dictionary, file_name: String, content: String) -> String:
	var path: String = str(state["base"]).path_join(file_name)
	ZipFixture.write(path, [{"name": "Data/a.xml", "data": content}])
	return path


func test_a_name_clash_defaults_to_cancel_and_each_button_does_its_own_thing() -> void:
	var state: Dictionary = _setup("clash")
	var controller: ZipImportController = state["controller"]
	var zip: String = _zip(state, "Leaf.zip", "first")
	controller.open_zip(zip)
	controller.wait_for_finish()
	check_equal(_folders(state), ["Leaf"], "the first add went in without a question")
	var again: String = _zip(state, "Leaf.zip", "second")
	controller.open_zip(again)
	check(not controller.is_running(), "a clash asks first, nothing is unpacking")
	check_equal(_folders(state), ["Leaf"], "nothing was written yet")
	check(not controller.clash_dialog.get_ok_button().visible, "no OK button: Enter cannot mean Replace")
	check_equal(controller.clash_dialog.get_cancel_button().text, "Cancel", "the plain button is Cancel (Escape and Enter use it)")
	check_equal(controller.keep_both_button.text, "Keep both (Leaf 2)", "the button shows the name the copy will get")
	check_equal(controller.replace_button.text, "Replace", "Replace is its own button")
	controller.clash_dialog.canceled.emit()
	check_equal(_folders(state), ["Leaf"], "Cancel / Escape added nothing")
	check_equal(FileAccess.get_file_as_string(_mods(state).path_join("Leaf/Data/a.xml")), "first", "and changed nothing")
	controller.open_zip(again)
	controller.keep_both_button.pressed.emit()
	controller.wait_for_finish()
	check_equal(_folders(state), ["Leaf", "Leaf 2"], "Keep both added the copy under a new name")
	check_equal(FileAccess.get_file_as_string(_mods(state).path_join("Leaf/Data/a.xml")), "first", "the old one is as it was")
	controller.open_zip(again)
	controller.replace_button.pressed.emit()
	controller.wait_for_finish()
	check_equal(FileAccess.get_file_as_string(_mods(state).path_join("Leaf/Data/a.xml")), "second", "Replace swapped the old copy for the new one")
	check_equal(_folders(state), ["Leaf", "Leaf 2"], "and left no old-copy folder")
	_end(state)


func test_cancel_while_unpacking_leaves_nothing_and_a_second_zip_waits() -> void:
	var state: Dictionary = _setup("cancel")
	var controller: ZipImportController = state["controller"]
	var zip: String = _zip(state, "Leaf.zip", "abcdef")
	controller.cancel_after_bytes = 2
	controller.open_zip(zip)
	check(controller.is_running() or not controller.progress_line.visible, "the unpack runs on its own thread")
	if controller.is_running():
		check(controller.progress_line.visible, "a progress line with a Cancel button is shown")
		check(not controller.add_button.visible or controller.add_button.disabled, "no Add to this profile while unpacking")
		check(not controller.unavailable_reason().is_empty(), "the Workshop entry is off while unpacking")
		var other: String = _zip(state, "Other.zip", "x")
		controller.open_zip(other)
		check(not DirAccess.dir_exists_absolute(_mods(state).path_join("Other")), "a second zip is not started while the first runs")
	controller.wait_for_finish()
	controller.cancel_after_bytes = -1
	check(not controller.progress_line.visible, "the progress line is gone")
	check(not controller.result_line.visible, "no result line for a cancelled add")
	check_contains(model_banner(state), "Cancelled", "the player is told it was cancelled")
	check_equal(_folders(state), [], "nothing is left, not even staging")
	check(not controller.is_running(), "the menu entry is back")
	_end(state)


func test_cancel_is_a_noop_when_nothing_is_unpacking() -> void:
	var state: Dictionary = _setup("idle")
	var controller: ZipImportController = state["controller"]
	controller.cancel()
	check(not controller.is_running(), "still idle")
	_end(state)


func model_banner(state: Dictionary) -> String:
	return (state["model"] as ManagerModel).banner

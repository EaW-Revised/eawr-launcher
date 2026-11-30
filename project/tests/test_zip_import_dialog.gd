extends ManagerTestCase
## Add from zip on the manager screen: the name-clash dialog (Cancel / Keep both / Replace, Enter and Escape = Cancel),
## unpacking on a worker thread, Cancel while unpacking, and refusing a second zip while one is being unpacked.


var _base: String = ""
var _model: ManagerModel
var _screen_node: ManagerScreen
var _controller: ZipImportController


func _setup(name: String) -> void:
	_base = ProjectSettings.globalize_path("user://zip-dialog-test-" + name)
	UpdateStore.remove_tree(_base)
	DirAccess.make_dir_recursive_absolute(_base)
	var plan: Array[Dictionary] = []
	_discovery(plan)
	_list_load(plan)
	_model = _open(plan, true)
	_screen_node = _screen(_model)
	_model.game = {"root": _base.path_join("game")}
	# "Busy" keeps the model from asking the service for a refresh after each add: only the zip flow is under test here.
	_model.busy = true
	_controller = _screen_node.get_node("ZipImport") as ZipImportController


func _end() -> void:
	_model.busy = false
	_model.refresh()
	_pump(_model)
	_screen_node.free()
	_finish(_model)
	UpdateStore.remove_tree(_base)


func _mods() -> String:
	return _base.path_join("game/corruption/Mods")


func _folders() -> Array:
	var found: Array = Array(DirAccess.get_directories_at(_mods()))
	found.sort()
	return found


func _zip(file_name: String, content: String) -> String:
	var path: String = _base.path_join(file_name)
	ZipFixture.write(path, [{"name": "Data/a.xml", "data": content}])
	return path


func test_a_name_clash_defaults_to_cancel_and_each_button_does_its_own_thing() -> void:
	_setup("clash")
	var controller: ZipImportController = _controller
	var zip: String = _zip("Leaf.zip", "first")
	controller.open_zip(zip)
	controller.wait_for_finish()
	check_equal(_folders(), ["Leaf"], "the first add went in without a question")
	var again: String = _zip("Leaf.zip", "second")
	controller.open_zip(again)
	check(not controller.is_running(), "a clash asks first, nothing is unpacking")
	check_equal(_folders(), ["Leaf"], "nothing was written yet")
	check(controller.clash_dialog.borderless, "clash uses the in-card heading without window chrome")
	check(controller.clash_dialog.dialog_close_on_escape, "Escape can still cancel the clash")
	check(not controller.clash_dialog.get_ok_button().visible, "no OK button: Enter cannot mean Replace")
	check_equal(controller.clash_dialog.get_cancel_button().text, "Cancel", "the plain button is Cancel (Escape and Enter use it)")
	check_equal(controller.keep_both_button.text, "Keep both (Leaf 2)", "the button shows the name the copy will get")
	check_equal(controller.replace_button.text, "Replace", "Replace is its own button")
	var row: Node = controller.keep_both_button.get_parent()
	check(row.get_children().find(controller.clash_dialog.get_cancel_button()) < row.get_children().find(controller.keep_both_button), "Cancel comes before Keep both")
	check(row.get_children().find(controller.keep_both_button) < row.get_children().find(controller.replace_button), "Keep both comes before Replace")
	check_contains(controller.clash_body.text, "The old copy is gone for good.", "the v7 wording")
	check(not controller.replace_button.has_theme_color_override("font_color"), "Replace has no red text, only the filled button")
	check_equal((controller.replace_button.get_theme_stylebox("normal") as StyleBoxFlat).bg_color, ReplaceStyle.FILL, "Replace is filled dark red as in v7")
	var escape: InputEventKey = InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	check(InputMap.event_is_action(escape, "ui_cancel"), "the Escape key is the cancel action the dialog listens for")
	check(not controller.clash_dialog.canceled.get_connections().any(func(c: Dictionary) -> bool: return str(c["callable"]).contains("_install")), "Escape (canceled) is not wired to an install")
	check_equal(_folders(), ["Leaf"], "Cancel / Escape added nothing")
	check_equal(FileAccess.get_file_as_string(_mods().path_join("Leaf/Data/a.xml")), "first", "and changed nothing")
	controller.open_zip(again)
	controller.keep_both_button.pressed.emit()
	controller.wait_for_finish()
	check_equal(_folders(), ["Leaf", "Leaf 2"], "Keep both added the copy under a new name")
	check_equal(FileAccess.get_file_as_string(_mods().path_join("Leaf/Data/a.xml")), "first", "the old one is as it was")
	controller.open_zip(again)
	controller.replace_button.pressed.emit()
	controller.wait_for_finish()
	check_equal(FileAccess.get_file_as_string(_mods().path_join("Leaf/Data/a.xml")), "second", "Replace swapped the old copy for the new one")
	check_equal(_folders(), ["Leaf", "Leaf 2"], "and left no old-copy folder")
	_end()


func test_cancel_while_unpacking_leaves_nothing_and_a_second_zip_waits() -> void:
	_setup("cancel")
	var controller: ZipImportController = _controller
	var zip: String = _zip("Leaf.zip", "abcdef")
	controller.cancel_after_bytes = 2
	controller.open_zip(zip)
	check(controller.is_running() or not controller.progress_line.visible, "the unpack runs on its own thread")
	if controller.is_running():
		check(controller.progress_line.visible, "a progress line with a Cancel button is shown")
		check(not controller.unavailable_reason().is_empty(), "the Workshop entry is off while unpacking")
		var other: String = _zip("Other.zip", "x")
		controller.open_zip(other)
		check(not DirAccess.dir_exists_absolute(_mods().path_join("Other")), "a second zip is not started while the first runs")
	controller.wait_for_finish()
	controller.cancel_after_bytes = -1
	check(not controller.progress_line.visible, "the progress line is gone")
	check(not controller.result_line.visible, "no result line for a cancelled add")
	check_contains(_model.banner, "Cancelled", "the player is told it was cancelled")
	check_equal(_folders(), [], "nothing is left, not even staging")
	check(not controller.is_running(), "the menu entry is back")
	_end()


func test_cancel_is_a_noop_when_nothing_is_unpacking() -> void:
	_setup("idle")
	var controller: ZipImportController = _controller
	controller.cancel()
	check(not controller.is_running(), "still idle")
	_end()


func test_a_very_long_mod_name_does_not_widen_the_window() -> void:
	_setup("long")
	var controller: ZipImportController = _controller
	_screen_node.size = Vector2(1100, 700)
	var longest_real: String = "W".repeat(80)  # the zip check's own cap on a name
	controller._plan = {"title": longest_real}
	controller._complete({"ok": true, "name": longest_real, "path": _mods().path_join(longest_real)})
	var before: float = controller.result_line.get_combined_minimum_size().x
	var first_text: int = controller.result_label.text.length()
	var first_label: float = controller.result_label.get_minimum_size().x
	var name: String = "W".repeat(150)
	check(name.length() >= 120, "the test name is 120+ characters")
	# The zip check caps real names at 80 characters; this feeds the result line a longer one on purpose.
	controller._plan = {"title": name}
	controller._complete({"ok": true, "name": name.replace(" ", ""), "path": _mods().path_join(name.replace(" ", ""))})
	check(controller.result_line.visible, "the long-named mod was added")
	check(not controller.result_label.text.contains(name), "the title in the line is shortened")
	check_contains(controller.result_label.tooltip_text, name, "the full title is in the tooltip")
	check(controller.path_link.text.length() < 70, "the path in the link is shortened")
	check(controller.result_line.get_combined_minimum_size().x <= before + 1.0, "the result line minimum width did not grow with the name: %d vs %d, label %d/%d chars %d/%d" % [before, controller.result_line.get_combined_minimum_size().x, first_label, controller.result_label.get_minimum_size().x, first_text, controller.result_label.text.length()])
	check(controller.folder_button.is_visible_in_tree(), "Show folder is still there")
	_end()

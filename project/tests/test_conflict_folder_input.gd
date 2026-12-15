extends TestCase
## The Conflicts tab's folder rows open from the real mouse and keys (game#215): the tree refuses new rows while it
## handles a click, so an opened folder must fill a moment later and keep its rows and its expander.


class Source extends ConflictSource:
	var rows: Dictionary = {}

	func layers() -> Array[String]:
		return ["rem", "cwh"]

	func layer_name(key: String) -> String:
		return key.to_upper()

	func entries(layer: String, section: String) -> Array[Dictionary]:
		var result: Array[Dictionary] = []
		var found: Array = rows.get(layer + "." + section, [])
		result.assign(found)
		return result


static func _entry(path: String, other: String = "") -> Dictionary:
	return {"path": path, "other": other, "archive": "", "reason": "", "identical": false}


## A big profile: 1,256 files in nested folders, 177 under one compressed path, 620 in one folder.
func _view() -> ConflictFilesView:
	var source: Source = Source.new()
	var wins: Array[Dictionary] = []
	for index: int in 1256:
		wins.append(_entry("data/art/textures/part%d/f%d.dds" % [index % 7, index], "rem" if index % 2 == 0 else "eaw"))
	for index: int in 5:
		wins.append(_entry("data/scripts/s%d.lua" % index, "eaw"))
	source.rows["cwh.wins"] = wins
	var dead: Array[Dictionary] = []
	for index: int in 177:
		dead.append(_entry("data/xml/units/space/u%d.xml" % index, "rem"))
	source.rows["cwh.dead"] = dead
	var loses: Array[Dictionary] = []
	for index: int in 620:
		loses.append(_entry("data/big/f%d.dds" % index, "rem"))
	source.rows["cwh.loses"] = loses
	source.rows["cwh.only"] = [_entry("data/a.lua"), _entry("data/b.lua")]
	var view: ConflictFilesView = ConflictFilesView.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(view)
	view.size = Vector2(760, 520)
	view.bind(source)
	view.show_layer("cwh")
	return view


func _frames(count: int = 3) -> void:
	for _frame: int in count:
		await (Engine.get_main_loop() as SceneTree).process_frame


func _click(view: ConflictFilesView, item: TreeItem, x: float, double: bool = false) -> void:
	var rect: Rect2 = view.tree.get_item_area_rect(item, 0)
	var at: Vector2 = view.tree.get_global_transform() * Vector2(x, rect.position.y + rect.size.y / 2.0)
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.double_click = double and pressed
		event.position = at
		event.global_position = at
		view.get_viewport().push_input(event)


func _key(view: ConflictFilesView, code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	view.get_viewport().push_input(event)
	await _frames()


func _arrow_x(item: TreeItem) -> float:
	var depth: int = 0
	var parent: TreeItem = item.get_parent()
	while parent != null and parent.get_parent() != null:
		depth += 1
		parent = parent.get_parent()
	return 4.0 + depth * 16.0 + 6.0


func test_a_folder_opened_by_a_click_keeps_its_rows_and_its_expander() -> void:
	var view: ConflictFilesView = _view()
	await _frames()
	var wins: TreeItem = view.tree.get_root().get_first_child()
	var data: TreeItem = wins.get_first_child()
	check_equal([data.get_text(0), data.collapsed, data.get_child_count() > 0], ["data", true, true], "a closed folder has its stand-in row")
	view.tree.set_selected(data, 0)
	_click(view, data, _arrow_x(data))
	await _frames()
	check(not data.collapsed, "the arrow opened it")
	check_equal(data.get_first_child().get_text(0), "art/textures", "the sub-folder is there")
	check(data.get_first_child().get_child_count() > 0, "and it has an expander of its own")
	view.free()


func test_right_and_left_keys_open_and_close_a_folder_down_to_its_files() -> void:
	var view: ConflictFilesView = _view()
	await _frames()
	view.tree.grab_focus()
	var wins: TreeItem = view.tree.get_root().get_first_child()
	var data: TreeItem = wins.get_first_child()
	view.tree.set_selected(data, 0)
	check(view.tree.has_focus() and view.tree.get_selected() == data, "focus %s selected %s" % [view.tree.has_focus(), view.tree.get_selected()])
	await _key(view, KEY_RIGHT)
	check(not data.collapsed and data.get_child_count() > 0, "Right opens the folder: coll %s kids %d" % [data.collapsed, data.get_child_count()])
	var textures: TreeItem = data.get_first_child()
	view.tree.set_selected(textures, 0)
	await _key(view, KEY_RIGHT)
	var part: TreeItem = textures.get_first_child()
	check(part != null and part.get_child_count() > 0, "Right opens the next one")
	view.tree.set_selected(part, 0)
	await _key(view, KEY_RIGHT)
	var file: TreeItem = part.get_first_child()
	check(file != null and ManagerState.object(file.get_metadata(0)).has("entry"), "down to a file")
	view.tree.set_selected(file, 0)
	await _key(view, KEY_LEFT)
	check_equal(view.tree.get_selected(), part, "Left on a file steps out to its folder")
	view.tree.set_selected(data, 0)
	await _key(view, KEY_LEFT)
	check(data.collapsed, "Left closes it again")
	view.tree.set_selected(data, 0)
	await _key(view, KEY_RIGHT)
	check(not data.collapsed and data.get_child_count() > 0, "and Right opens it again with its rows")
	view.free()


func test_the_compressed_path_row_of_a_large_section_opens_to_its_files() -> void:
	var view: ConflictFilesView = _view()
	await _frames()
	var dead: TreeItem = view.tree.get_root().get_first_child().get_next().get_next()
	var row: TreeItem = dead.get_first_child()
	check_equal(row.get_text(0), "data/xml/units/space", "one compressed row")
	check(row.get_child_count() > 0, "with an expander")
	view.tree.set_selected(row, 0)
	_click(view, row, _arrow_x(row))
	await _frames()
	check(not row.collapsed and row.get_child_count() == 177, "all its files are under it")
	view.free()


func test_a_double_click_on_a_file_opens_it_and_on_show_more_shows_more() -> void:
	var view: ConflictFilesView = _view()
	var opened: Array[String] = []
	view.open_requested.connect(func(path: String, _layer: String) -> void: opened.append(path))
	await _frames()
	var loses: TreeItem = view.tree.get_root().get_first_child().get_next()
	var folder: TreeItem = loses.get_first_child()
	view.tree.set_selected(folder, 0)
	_click(view, folder, _arrow_x(folder))
	await _frames()
	check_equal(folder.get_child_count(), ConflictFilesView.FOLDER_ROWS + 1, "a page of files and the more row")
	var file: TreeItem = folder.get_first_child()
	view.tree.set_selected(file, 0)
	_click(view, file, 80.0, true)
	await _frames()
	check_equal(opened.size(), 1, "a double-click opens the file to compare")
	var more: TreeItem = folder.get_child(folder.get_child_count() - 1)
	view.tree.scroll_to_item(more)
	await _frames()
	view.tree.set_selected(more, 0)
	_click(view, more, 80.0, true)
	await _frames()
	check_equal(folder.get_child_count(), 620, "Show more adds the rest, and no more row")
	view.free()

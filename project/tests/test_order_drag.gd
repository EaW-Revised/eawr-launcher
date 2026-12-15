extends OrderTestCase
## Separator groups through the real input path (game#10216): mouse press, motion and release on the load order
## list, the right-click menu, the Remove button and Alt+arrows. Nothing here calls a move function directly.

const START: String = "[Visuals] Alpha Bravo [Gameplay] Charlie Delta [Audio] Echo Foxtrot"
const ABOVE: float = 0.25
const BELOW: float = 0.75

var _model: ManagerModel
var _view: ManagerScreen
var _editor: LoadOrderEditor
var _list: LoadOrderTree
var _host: SubViewport


func test_drag_a_group_up_and_down_with_its_mods() -> void:
	await _open_groups()
	await _drag("[Audio]", "[Visuals]", ABOVE)
	check_equal(_layout(), "[Audio] Echo Foxtrot [Visuals] Alpha Bravo [Gameplay] Charlie Delta", "group dragged to the top")
	await _drag("[Audio]", "Delta", BELOW)
	check_equal(_layout(), "[Visuals] Alpha Bravo [Gameplay] Charlie Delta [Audio] Echo Foxtrot", "group dragged back to the end")
	await _drag("[Visuals]", "[Audio]", ABOVE)
	check_equal(_layout(), "[Gameplay] Charlie Delta [Visuals] Alpha Bravo [Audio] Echo Foxtrot", "group dragged between groups")
	_close()


func test_a_group_is_never_dropped_inside_another() -> void:
	await _open_groups()
	await _drag("[Audio]", "Alpha", BELOW)
	check_equal(_layout(), START, "no drop between another group's mods")
	check(not _editor.dirty, "a refused drop changes nothing")
	_close()


func test_drag_mods_into_out_of_and_between_groups() -> void:
	await _open_groups()
	await _drag("Charlie", "[Gameplay]", ABOVE)
	check_equal(_layout(), "[Visuals] Alpha Bravo Charlie [Gameplay] Delta [Audio] Echo Foxtrot", "to the end of the group above")
	check(_editor.dirty, "a change of group alone is a change to save")
	await _drag("Alpha", "[Audio]", BELOW)
	check_equal(_layout(), "[Visuals] Bravo Charlie [Gameplay] Delta [Audio] Alpha Echo Foxtrot", "into a group by its heading")
	await _drag("Bravo", "[-]", BELOW)
	check_equal(_layout(), "[Visuals] Charlie [Gameplay] Delta [Audio] Alpha Echo Foxtrot [-] Bravo", "out of every group")
	await _drag("Charlie", "Echo", BELOW)
	check_equal(_layout(), "[Visuals] [Gameplay] Delta [Audio] Alpha Echo Charlie Foxtrot [-] Bravo", "no other mod changes group")
	await _drag("Delta", "Bravo", BELOW)
	check_equal(_layout(), "[Visuals] [Gameplay] [Audio] Alpha Echo Charlie Foxtrot [-] Bravo Delta", "to the end of the order")
	await _drag("Alpha", OrderListRows.MODS_HEADING, BELOW)
	check_equal(_layout(), "[Visuals] [Gameplay] [Audio] Alpha Echo Charlie Foxtrot [-] Bravo Delta", "nothing goes above the first heading")
	_close()


func test_selected_mods_drag_together() -> void:
	await _open_groups()
	await _click("Alpha")
	await _click("Charlie", true)
	await _drag("Charlie", "Foxtrot", BELOW)
	check_equal(_layout(), "[Visuals] Bravo [Gameplay] Delta [Audio] Echo Foxtrot Alpha Charlie", "both selected mods move")
	_close()


func test_collapsed_groups_move_whole_and_open_for_a_dropped_mod() -> void:
	await _open_groups()
	await _click("[Gameplay]")
	await _key(KEY_ENTER)
	check(not _row("Charlie").visible, "Enter collapses the group")
	await _drag("[Visuals]", "[Gameplay]", BELOW)
	check_equal(_layout(), "[Gameplay] Charlie Delta [Visuals] Alpha Bravo [Audio] Echo Foxtrot", "dropped below the whole collapsed group")
	check(not _row("Charlie").visible, "the group stays collapsed")
	await _drag("Echo", "[Gameplay]", BELOW)
	check_equal(_layout(), "[Gameplay] Echo Charlie Delta [Visuals] Alpha Bravo [Audio] Foxtrot", "into the collapsed group")
	check(_row("Echo").visible, "the group opens so the mod stays in view")
	_close()


func test_alt_arrows_move_mods_over_headings_and_groups_over_groups() -> void:
	await _open_groups()
	await _click("Charlie")
	await _key(KEY_UP, true)
	check_equal(_layout(), "[Visuals] Alpha Bravo Charlie [Gameplay] Delta [Audio] Echo Foxtrot", "one press, one row: above the heading")
	await _key(KEY_DOWN, true)
	check_equal(_layout(), START, "and back under it")
	await _click("[Audio]")
	await _key(KEY_UP, true)
	check_equal(_layout(), "[Visuals] Alpha Bravo [Audio] Echo Foxtrot [Gameplay] Charlie Delta", "a group moves over a group")
	await _key(KEY_DOWN, true)
	check_equal(_layout(), START, "and back")
	_close()


func test_remove_a_separator_from_the_menu_and_the_delete_key() -> void:
	await _open_groups()
	await _click("[Gameplay]", false, MOUSE_BUTTON_RIGHT)
	var menu: PopupMenu = _editor.extras.menu
	check(menu.visible, "right-click opens the menu on a heading")
	check_equal(menu.get_item_text(3), "Remove separator", "the menu offers removal")
	check(not menu.is_item_disabled(3), "removal is on")
	menu.hide()
	menu.id_pressed.emit(3)
	await _settle()
	check_equal(_layout(), "[Visuals] Alpha Bravo Charlie Delta [Audio] Echo Foxtrot", "its mods stay where they are")
	await _click("[Audio]")
	await _key(KEY_DELETE)
	check_equal(_layout(), "[Visuals] Alpha Bravo Charlie Delta Echo Foxtrot", "the Delete key removes the heading")
	await _click("Bravo", false, MOUSE_BUTTON_RIGHT)
	check_equal(menu.get_item_text(3), "Remove from profile", "mods keep their own entry")
	menu.hide()
	_close()


func test_removing_a_separator_opens_the_collapsed_group_that_takes_its_mods() -> void:
	await _open_groups()
	await _click("[Visuals]")
	await _key(KEY_ENTER)
	check(not _row("Alpha").visible, "the group above is collapsed")
	await _click("[Gameplay]")
	await _key(KEY_DELETE)
	check_equal(_layout(), "[Visuals] Alpha Bravo Charlie Delta [Audio] Echo Foxtrot", "its mods join the group above")
	check(_row("Charlie").visible and _row("Alpha").visible, "which opens, so no mod vanishes")
	_close()


func test_a_locked_profile_does_not_move_or_remove_groups() -> void:
	await _open_groups()
	_model.game_profile = str(_model.selected.get("id", ""))
	_view.render()
	await _settle()
	await _drag("[Audio]", "[Visuals]", ABOVE)
	await _drag("Alpha", "Foxtrot", BELOW)
	await _click("[Audio]", false, MOUSE_BUTTON_RIGHT)
	check(_editor.extras.menu.is_item_disabled(3), "removal is off")
	_editor.extras.menu.hide()
	check_equal(_layout(), START, "nothing moves")
	_close()


func _open_groups() -> void:
	_model = _open([], true)
	_view = _screen(_model)
	_editor = _view.get_node("%LoadOrder") as LoadOrderEditor
	_list = _view.get_node("%Layers") as LoadOrderTree
	var layers: Array[Dictionary] = []
	# Stored strongest first; the list shows it the other way up (START).
	for mod: String in ["Foxtrot", "Echo", "Delta", "Charlie", "Bravo", "Alpha"]:
		layers.append({"key": "mods:" + mod, "root": "<fixture>/" + mod})
	_editor.draft["layers"] = layers
	_editor.draft["separators"] = [{"id": "audio", "before": 0, "label": "Audio"},
		{"id": "gameplay", "before": 2, "label": "Gameplay"}, {"id": "visuals", "before": 4, "label": "Visuals"}]
	_editor.draft["collapsed"] = {}
	_editor.extras.collapsed = {}
	_editor.render()
	# A drop asks its viewport where the pointer is. The headless window cannot say (and is tiny); a SubViewport
	# takes the position from the events pushed into it.
	_host = SubViewport.new()
	_host.size = Vector2i(1280, 900)
	var tree: SceneTree = _view.get_tree()
	await tree.process_frame
	tree.root.add_child(_host)
	_view.reparent(_host)
	# All rows must be on screen: a pointer cannot reach a scrolled-away row.
	_list.custom_minimum_size = Vector2(500, 420)
	await _settle()
	check_equal(_layout(), START, "fixture")


func _close() -> void:
	_view.free()
	_host.free()
	_finish(_model)


func _settle() -> void:
	for frame: int in 3:
		await _list.get_tree().process_frame


## The list as the player sees it, top to bottom, without the fixed base rows.
func _layout() -> String:
	var names: PackedStringArray = PackedStringArray()
	var row: TreeItem = _list.get_root().get_first_child()
	var layers: Array[Dictionary] = ManagerState.rows(_editor.draft.get("layers"))
	while row != null:
		if row.get_metadata(0) is int:
			names.append(str(layers[int(str(row.get_metadata(0)))].get("key", "")).trim_prefix("mods:"))
		elif row.get_metadata(0) is Dictionary:
			names.append(_heading_name(row))
		row = row.get_next()
	# The ungrouped heading with nothing under it is left out.
	if not names.is_empty() and names[-1] == "[-]":
		names.remove_at(names.size() - 1)
	return " ".join(names)


static func _heading_name(row: TreeItem) -> String:
	return "[-]" if ManagerState.object(row.get_metadata(0)).get("loose") == true else "[%s]" % row.get_text(0).substr(2)


func _row(name: String) -> TreeItem:
	var row: TreeItem = _list.get_root().get_first_child()
	var layers: Array[Dictionary] = ManagerState.rows(_editor.draft.get("layers"))
	while row != null:
		var shown: String = row.get_text(LoadOrderTree.COL_NAME)
		if row.get_metadata(0) is int:
			shown = str(layers[int(str(row.get_metadata(0)))].get("key", "")).trim_prefix("mods:")
		elif row.get_metadata(0) is Dictionary:
			shown = _heading_name(row)
		elif row.get_text(0) == OrderListRows.MODS_HEADING:
			shown = OrderListRows.MODS_HEADING
		if shown == name:
			return row
		row = row.get_next()
	return null


## A point on the row's name column, `height` of the way down the row.
func _point(name: String, height: float) -> Vector2:
	var row: TreeItem = _row(name)
	var line: Rect2 = _list.get_item_area_rect(row, 0)
	var column: Rect2 = _list.get_item_area_rect(_list.get_root().get_first_child().get_next(), LoadOrderTree.COL_NAME)
	var local: Vector2 = Vector2(column.get_center().x, line.position.y + line.size.y * height)
	check(_list.get_item_at_position(local) == row, "the pointer is on " + name)
	return _list.global_position + local


func _mouse(position: Vector2, button: MouseButton, pressed: bool, ctrl: bool = false) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and button == MOUSE_BUTTON_LEFT else 0
	event.pressed = pressed
	event.ctrl_pressed = ctrl
	event.position = position
	event.global_position = position
	_list.get_viewport().push_input(event)


func _motion(from: Vector2, to: Vector2) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.position = to
	event.global_position = to
	event.relative = to - from
	_list.get_viewport().push_input(event)


func _drag(source: String, target: String, height: float) -> void:
	var from: Vector2 = _point(source, 0.5)
	var to: Vector2 = _point(target, height)
	_mouse(from, MOUSE_BUTTON_LEFT, true)
	var last: Vector2 = from
	for step: int in range(1, 9):
		var next: Vector2 = from.lerp(to, step / 8.0)
		_motion(last, next)
		last = next
	_mouse(to, MOUSE_BUTTON_LEFT, false)
	await _settle()


func _press(position: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT, ctrl: bool = false) -> void:
	_mouse(position, button, true, ctrl)
	_mouse(position, button, false, ctrl)
	await _settle()


func _click(name: String, ctrl: bool = false, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	await _press(_point(name, 0.5), button, ctrl)


func _key(keycode: Key, alt: bool = false) -> void:
	_list.grab_focus()
	for pressed: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.alt_pressed = alt
		event.pressed = pressed
		_list.get_viewport().push_input(event)
	await _settle()

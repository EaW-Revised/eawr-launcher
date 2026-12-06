extends OrderTestCase
## Exercise the Tree's actual checkbox input, including its item_edited signal.


func test_checkbox_edit_defers_tree_rebuild() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	await tree.get_tree().process_frame
	await tree.get_tree().process_frame
	var row: TreeItem = tree.get_root().get_first_child()
	row.select(LoadOrderTree.COL_NAME)
	var count: int = tree.get_root().get_child_count()
	var edited: Array[bool] = [false]
	tree.item_edited.connect(func() -> void: edited[0] = true)
	var area: Rect2 = tree.get_item_area_rect(row, 1)
	var position: Vector2 = tree.global_position + Vector2(area.position.x + 8.0, area.get_center().y)
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = position
		event.global_position = position
		tree.get_viewport().push_input(event)
	check(edited[0], "checkbox generated item_edited")
	check_equal(ManagerState.rows(editor.draft.get("layers"))[0].get("enabled"), false, "draft changes immediately")
	check(tree.get_root().get_first_child() == row, "tree remains intact during input")
	await tree.get_tree().process_frame
	await tree.get_tree().process_frame
	check_equal(tree.get_root().get_child_count(), count, "deferred render keeps all rows")
	row = tree.get_root().get_first_child()
	check(not row.is_checked(1), "rebuilt checkbox reflects draft")
	check(row.is_selected(LoadOrderTree.COL_NAME), "selection survives rebuild")
	screen.free()
	_finish(model)

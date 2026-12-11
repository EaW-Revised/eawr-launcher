extends OrderTestCase
## The details pane shows the description, source and folder, and no technical block.


func test_details_show_no_technical_block() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var key: String = str(model.records[0].get("key", ""))
	model.records[0].erase("version")
	model.records[0]["updated"] = "2026-01-02"
	model.records[0]["metadata"] = {"modinfo": {"version": "1.5.5", "summary": "[b]Big[/b] mod", "icon": "icon.png", "languages": ["en"]}}
	editor.add_layer(model.records[0])
	editor.render()
	var row: TreeItem = _layer_row(editor._tree, 0)
	check_equal(editor._tree.get_column_title(LoadOrderTree.COL_NAME), "Mod", "mod column")
	check_equal(editor._tree.get_column_title(LoadOrderTree.COL_SOURCE), "Source", "source column")
	check(not row.get_text(LoadOrderTree.COL_NAME).is_empty(), "mod name remains visible")
	editor._selected = ManagerState.rows(editor.draft.get("layers")).size() - 1
	model.workshop_descriptions[key] = "A cached description"
	editor.extras.show_details()
	var text: String = editor.extras.details.text
	check(text.begins_with("Description\nA cached description"), "description appears before source")
	check_contains(text, "Folder:", "folder appears in main details")
	for label: String in ["Priority:", "Files:", "Picture:", "ID:", "Version:", "Updated:", "State:", "Load check:"]:
		check(not text.contains(label), "no %s line" % label)
	for child: Node in editor.extras.details.get_parent().get_children():
		check(not (child is Button), "no Technical toggle under the text")
	check(editor.extras.details.get_theme_font("font") is SystemFont, "fixed-width face")
	model.records[0]["metadata"] = {}
	editor.render()
	row = _layer_row(editor._tree, 0)
	check_equal(editor._tree.columns, 6, "#, enable checkbox, icon, name, overwritten files (empty without an index), source")
	editor.extras.show_details()
	check(not editor.extras.details.text.contains("Summary"), "absent modinfo shows no summary")
	check_equal(key, str(model.records[0].get("key", "")), "fixture unchanged")
	screen.free()
	_finish(model)

extends OrderTestCase
## The details pane retains modinfo and update data when the list uses the compact columns.


func test_version_column_and_details_show_modinfo() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var key: String = str(model.records[0].get("key", ""))
	model.records[0].erase("version")
	model.records[0]["updated"] = "2026-01-02"
	model.records[0]["metadata"] = {"modinfo": {"version": "1.5.5", "summary": "[b]Big[/b] mod", "icon": "icon.png", "languages": ["en"]}}
	editor.add_layer(model.records[0])
	editor.render()
	var row: TreeItem = editor._tree.get_root().get_first_child()
	check_equal(editor._tree.get_column_title(LoadOrderTree.COL_NAME), "Mod", "mod column")
	check_equal(editor._tree.get_column_title(LoadOrderTree.COL_SOURCE), "Source", "source column")
	check(not row.get_text(LoadOrderTree.COL_NAME).is_empty(), "mod name remains visible")
	editor._selected = ManagerState.rows(editor.draft.get("layers")).size() - 1
	editor.extras.show_details()
	var text: String = editor.extras.details.text
	check_contains(text, "
Version:   1.5.5
", "details show the version as an aligned line")
	check_contains(text, "
Updated:   2026-01-02
", "details retain the update date")
	check_contains(text, "Summary:\nBig mod", "details show the plain summary")
	check(not text.contains("[b]"), "no BBCode in the details")
	check(not text.contains("


"), "no large gaps")
	check(text.begins_with("Source:    "), "v7 block starts with the source line")
	for label: String in ["Folder:    ", "Priority:  ", "Files:     ", "Picture:   "]:
		check_contains(text, "
" + label, "v7 block line " + label.strip_edges())
	check_contains(text, "
Languages: en
", "other modinfo fields stay, one line each")
	check(editor.extras.details.get_theme_font("font") is SystemFont, "fixed-width face")
	model.records[0]["metadata"] = {}
	editor.render()
	row = editor._tree.get_root().get_first_child()
	check_equal(editor._tree.columns, 5, "compact list: #, enable checkbox, icon, name, source")
	editor.extras.show_details()
	check(not editor.extras.details.text.contains("Summary"), "absent modinfo shows no summary")
	check(not editor.extras.details.text.contains("Version:"), "absent modinfo shows no version line")
	check_equal(key, str(model.records[0].get("key", "")), "fixture unchanged")
	screen.free()
	_finish(model)

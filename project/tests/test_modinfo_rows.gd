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
	model.workshop_descriptions[key] = "A cached description"
	editor.extras.show_details()
	var text: String = editor.extras.details.text
	check(text.begins_with("Description\nA cached description"), "description appears before source")
	check_contains(text, "Folder:", "folder appears in main details")
	check(not text.contains("Priority:"), "technical fields start collapsed")
	editor.extras.technical.button_pressed = true
	text = editor.extras.details.text
	check_contains(text, "Version:   1.5.5", "version remains reachable")
	check_contains(text, "Updated:   2026-01-02", "update remains reachable")
	check_contains(text, "Languages: en", "other modinfo fields remain reachable")
	check_contains(text, "Priority:", "priority remains reachable")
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

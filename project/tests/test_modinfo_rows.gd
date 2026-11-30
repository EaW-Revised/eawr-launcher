extends OrderTestCase
## The Version column and the details pane read the modinfo of the service record (#8962, #8963).


func test_version_column_and_details_show_modinfo() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var key: String = str(model.records[0].get("key", ""))
	model.records[0].erase("version")
	model.records[0]["metadata"] = {"modinfo": {"version": "1.5.5", "summary": "[b]Big[/b] mod", "icon": "icon.png", "languages": ["en"]}}
	editor.add_layer(model.records[0])
	editor.render()
	var row: TreeItem = editor._tree.get_root().get_first_child()
	check_equal(row.get_text(4), "1.5.5", "Version column filled from metadata.modinfo.version")
	editor._selected = ManagerState.rows(editor.draft.get("layers")).size() - 1
	editor.extras.show_details()
	var text: String = editor.extras.details.text
	check_contains(text, "Version: 1.5.5", "details show the version")
	check_contains(text, "Summary:\nBig mod", "details show the plain summary")
	check(not text.contains("[b]"), "no BBCode in the details")
	model.records[0]["metadata"] = {}
	editor.render()
	row = editor._tree.get_root().get_first_child()
	check_equal(row.get_text(4), "", "absent modinfo leaves the Version column empty")
	editor.extras.show_details()
	check(not editor.extras.details.text.contains("Summary"), "absent modinfo shows no summary")
	check(not editor.extras.details.text.contains("Version:"), "absent modinfo shows no version line")
	check_equal(key, str(model.records[0].get("key", "")), "fixture unchanged")
	screen.free()
	_finish(model)

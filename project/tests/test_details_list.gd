extends OrderTestCase
## List and details of the redesign: base-game Source text, the real layer count and the warning glyph.


func _editor(model: ManagerModel) -> LoadOrderEditor:
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(model.records[0])
	return editor


func test_base_game_rows_say_base_game_in_source() -> void:
	var model: ManagerModel = _open([], true)
	var editor: LoadOrderEditor = _editor(model)
	editor.render()
	var rows: Array[TreeItem] = []
	var row: TreeItem = editor._tree.get_root().get_first_child()
	while row != null:
		rows.append(row)
		row = row.get_next()
	var base: TreeItem = rows[rows.size() - 1]
	var expansion: TreeItem = rows[rows.size() - 2]
	check_equal(base.get_text(LoadOrderTree.COL_SOURCE), "Base game", "EaW source")
	check_equal(expansion.get_text(LoadOrderTree.COL_SOURCE), "Base game", "FoC source")
	check_equal(base.get_text(LoadOrderTree.COL_NAME), "Empire at War", "name unchanged")
	check_contains(base.get_tooltip_text(LoadOrderTree.COL_NAME), "Always last", "the fixed position stays in the tooltip")
	_finish(model)


func test_details_header_shows_the_real_layer_count() -> void:
	var model: ManagerModel = _open([], true)
	var editor: LoadOrderEditor = _editor(model)
	var key: String = str(model.records[0].get("key", ""))
	editor.render()
	editor._selected = ManagerState.rows(editor.draft.get("layers")).size() - 1
	editor.extras.show_details()
	check_equal(editor.extras.chain_layers(key), 1, "no known parent is one layer")
	check(editor.extras.picture_priority.text.is_empty(), "technical counts stay out of the header")
	model.records[0]["parents"] = ["workshop:11111"]
	editor.add_layer({"key": "workshop:11111", "name": "Base", "state": "installed"})
	editor.render()
	check_equal(editor.extras.chain_layers(key), 2, "a parent in the order makes two layers")
	model.records[0]["parents"] = ["workshop:11111", "workshop:22222"]
	check_equal(editor.extras.chain_layers(key), 2, "a parent that is not in the order is not counted")
	_finish(model)


func test_warning_glyph_only_for_what_a_player_must_act_on() -> void:
	check(OrderListRows.needs_action("missing", false, true), "missing warns")
	check(OrderListRows.needs_action("broken", false, true), "broken warns")
	check(OrderListRows.needs_action("invalid", false, true), "invalid warns")
	check(OrderListRows.needs_action("installed", true, true), "a missing collection member warns")
	check(not OrderListRows.needs_action("needs-update", false, true), "update available does not warn")
	check(not OrderListRows.needs_action("downloading", false, true), "downloading does not warn")
	check(not OrderListRows.needs_action("installed", false, true), "installed does not warn")
	check(not OrderListRows.needs_action("unknown", false, true), "unknown does not warn")
	check(not OrderListRows.needs_action("missing", false, false), "nothing while discovery runs")
	check(not OrderListRows.needs_action("missing", true, false), "nothing for a collection member while discovery runs")


func test_rows_show_the_glyph_per_state() -> void:
	var model: ManagerModel = _open([], true)
	var editor: LoadOrderEditor = _editor(model)
	var expected: Dictionary = {"installed": false, "needs-update": false, "downloading": false, "missing": true, "broken": true}
	for state: String in expected:
		model.records[0]["state"] = state
		editor.render()
		var row: TreeItem = editor._tree.get_root().get_first_child()
		check_equal(row.get_text(LoadOrderTree.COL_NAME).ends_with(" ⚠"), expected[state], "glyph for state %s" % state)
	model.records[0]["state"] = "needs-update"
	model.workshop_updates = {str(model.records[0].get("key", "")): true}
	editor.render()
	var update: TreeItem = editor._tree.get_root().get_first_child()
	check(not update.get_text(LoadOrderTree.COL_NAME).ends_with(" ⚠"), "update available has no glyph")
	check_contains(str(update.get_metadata(LoadOrderTree.COL_SOURCE)), "Update available", "the update indicator stays in the status")
	model.discovery_complete = false
	model.records[0]["state"] = "missing"
	editor.render()
	check(not editor._tree.get_root().get_first_child().get_text(LoadOrderTree.COL_NAME).ends_with(" ⚠"), "no glyph before discovery ends")
	_finish(model)

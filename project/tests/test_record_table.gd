extends FileConflictsTestCase
## Record table presentation, driven by the game repo's recorded records.jsonl answers
## (copied unchanged) plus small synthetic shapes for duplicates and nesting.

const CAPABILITIES: Array[String] = ["records.index", "records.get", "records.cancel"]


func test_recorded_transcript_columns_dropped_empty() -> void:
	var index_pages: Array[Dictionary] = []
	var details: Dictionary = {}
	for entry: Dictionary in _recorded("records"):
		var message: Dictionary = ManagerState.object(entry.get("msg"))
		var result: Dictionary = ManagerState.object(message.get("result"))
		if str(entry.get("dir")) != "s2c" or result.is_empty():
			continue
		if result.has("variant_chain"):
			details[str(result.get("id"))] = result
		elif result.has("rows") and result.has("layers"):
			index_pages.append(result)
	check(index_pages.size() >= 3 and details.has("A") and details.has("Removed"), "recorded index and detail answers present")
	_open_files(9)
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": CAPABILITIES}
	var records: RecordsModel = RecordsModel.new(client)
	records.sync(manager.selected, false)
	records.refresh()
	_answer(_latest_id(), index_pages[0])
	var order: Array[String] = records.layer_order
	check_equal(order, ["base", "expansion", "mods:parent", "mods:leaf"] as Array[String], "layers lowest priority first")
	var detail_a: Dictionary = details["A"]
	var detail_removed: Dictionary = details["Removed"]
	var a: RecordTable = RecordTable.build(detail_a, order, false)
	check_equal(a.titles[0], "Tag", "tag column")
	check_equal(a.titles[1], "Vanilla (effective)", "vanilla column")
	check_equal(a.titles[a.width() - 2], "Effective", "effective column")
	check_equal(a.titles[a.how_column()], "How", "how column")
	check(a.titles.has("mods:leaf") and a.titles.has("expansion"), "one column per layer that touches the object")
	for title: String in a.titles:
		check(not title.contains(" / "), "collapsed has no per-type sub-column: " + title)
	var speed: PackedStringArray = _row(a, "Speed")["cells"]
	check(speed[a.titles.find("mods:leaf")].contains("#1") and speed[a.titles.find("mods:leaf")].contains("#2"), "duplicates in one layer both shown")
	var expanded: RecordTable = RecordTable.build(detail_a, order, true)
	check(expanded.width() > a.width(), "variant chain adds per-type sub-columns")
	check(expanded.titles.has("mods:leaf / Base") and expanded.titles.has("mods:leaf / A"), "sub-column named layer / type")
	var empty_cells: PackedStringArray = _row(a, "Empty")["cells"]
	check(empty_cells.has("> (empty)"), "authored empty value explicit, winner marked")
	var removed: RecordTable = RecordTable.build(detail_removed, order, false)
	var cells: PackedStringArray = _row(removed, "Old")["cells"]
	check_equal(cells[removed.how_column()], "[-] DROPPED", "dropped has a text cue")
	check_equal(cells[removed.how_column() - 1], "(dropped)", "dropped effective cell")
	check_equal(cells[1], "removed", "vanilla value kept")
	_finish_files()


func test_duplicates_in_one_layer_and_nested_rows_line_up() -> void:
	var source: Dictionary = {"logical_path": "Data/XML/a.xml", "source_id": "loose", "layer_id": "mod", "line": 1, "column": 1}
	var child: Dictionary = {"name": "Child", "raw_text": "nested", "attributes": [], "children": [], "source": source}
	var node: Dictionary = {"name": "Tag", "raw_text": "", "attributes": [], "children": [child], "source": source}
	var first: Dictionary = {"object_id": "Unit", "source": source, "registry_order": 0, "definition_order": 0, "winner": false, "values": [node]}
	var second: Dictionary = first.duplicate(true)
	second["definition_order"] = 1
	second["winner"] = true
	var detail: Dictionary = {"id": "Unit", "variant_chain": ["Unit"], "tags": [{"tag": "Tag",
		"vanilla": [{"node": node, "provenance": "own", "source_object_id": "Base"}],
		"authored": [second, first],
		"effective": [{"node": node, "provenance": "overridden", "source_object_id": "Unit"}], "how": "overridden"}]}
	var table: RecordTable = RecordTable.build(detail, ["base", "mod"] as Array[String], false)
	check_equal(table.authored_keys.size(), 1, "one column per layer")
	var row: Dictionary = table.rows[0]
	var cells: PackedStringArray = row["cells"]
	check_equal(cells[2], "#1 (1 sub-tags) | #2 > (1 sub-tags)", "both duplicates shown, winner marked")
	check_contains(cells[1], "(from Base)", "inherited vanilla names its source type")
	var children: Array = row["children"]
	var nested: Dictionary = children[0]
	var nested_cells: PackedStringArray = nested["cells"]
	check_equal(nested_cells[0], "Child", "nested sub-tag row")
	check_equal(nested_cells[1], "nested", "vanilla sub-tag value on the same row")
	check_equal(nested_cells[2], "nested", "layer sub-tag value on the same row")


func test_view_expands_variant_chain_and_collapses_nested_rows() -> void:
	_open_files()
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": CAPABILITIES}
	var screen: ManagerScreen = _files_screen()
	var view: RecordsView = screen.get_node("%Records") as RecordsView
	var source: Dictionary = {"logical_path": "Data/XML/a.xml", "source_id": "loose", "layer_id": "mod", "line": 1, "column": 1}
	var child: Dictionary = {"name": "Child", "raw_text": "nested", "attributes": [], "children": [], "source": source}
	var node: Dictionary = {"name": "Tag", "raw_text": "", "attributes": [], "children": [child], "source": source}
	var own: Dictionary = {"object_id": "Unit", "source": source, "registry_order": 0, "definition_order": 0, "winner": true, "values": [node]}
	var inherited: Dictionary = own.duplicate(true)
	inherited["object_id"] = "Base"
	view.records.detail = {"id": "Unit", "variant_chain": ["Unit", "Base"], "tags": [{"tag": "Tag", "vanilla": [], "authored": [own, inherited], "effective": [], "how": "dropped"}]}
	view.render()
	var tree: Tree = view.get_node("%RecordTags") as Tree
	var row: TreeItem = tree.get_root().get_first_child()
	check_equal(row.get_text(tree.columns - 1), "[-] DROPPED", "classification is text")
	check_equal(row.get_first_child().get_text(0), "Child", "nested node is expandable")
	check(row.collapsed, "nested rows start collapsed")
	var before: int = tree.columns
	(view.get_node("%RecordVariant") as CheckBox).button_pressed = true
	check_equal(tree.columns, before + 1, "expanded chain adds the base type sub-column")
	screen.free()
	_finish_files()


func test_progress_follows_events_and_clears_when_ready() -> void:
	_open_files(9)
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": CAPABILITIES}
	var records: RecordsModel = RecordsModel.new(client)
	records.sync(manager.selected, false)
	records.refresh()
	var index: int = _latest_id()
	check_equal(records.progress, 0.0, "starts at zero")
	transport.replies.append(JSON.stringify({"event": "records.progress", "id": index, "data": {"stage": "vanilla", "done": 1, "total": 4}}))
	client.poll()
	check_equal(records.progress, 0.25, "fraction from done / total")
	_answer(index, {"chain_fingerprint": "f", "layers": [{"key": "base", "kind": "base", "priority": 3}, {"key": "mods:a", "kind": "mod", "priority": 0}], "counts": {}, "total": 0, "rows": [], "next_cursor": null})
	check_equal(records.progress, -1.0, "cleared when the index is ready")
	check_equal(records.layer_order, ["base", "mods:a"] as Array[String], "layer order lowest priority first")
	_finish_files()


func _recorded(name: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for line: String in FileAccess.get_file_as_string("res://tests/transcripts/%s.jsonl" % name).split("\n", false):
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary:
			var entry: Dictionary = parsed
			entries.append(entry)
	return entries


func _row(table: RecordTable, tag: String) -> Dictionary:
	for row: Dictionary in table.rows:
		var cells: PackedStringArray = row["cells"]
		if cells[0] == tag:
			return row
	return {"cells": PackedStringArray()}


func test_tab_hidden_without_protocol_1_9_and_shown_with_it() -> void:
	_open_files(8)
	var screen: ManagerScreen = _files_screen()
	var view: RecordsView = screen.get_node("%Records") as RecordsView
	var tabs: TabContainer = view.get_parent().get_parent() as TabContainer
	view.sync(false)
	check(tabs.is_tab_hidden(view.get_parent().get_index()), "older service: Records tab hidden")
	check_equal(view.records.note, "Save the profile and select it to inspect records.", "no error shown")
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": CAPABILITIES}
	view.sync(false)
	check(not tabs.is_tab_hidden(view.get_parent().get_index()), "protocol 1.9: Records tab shown")
	screen.free()
	_finish_files()


func test_repeated_cursor_is_reported_and_stops_paging() -> void:
	_open_files(9)
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": CAPABILITIES}
	var records: RecordsModel = RecordsModel.new(client)
	records.sync(manager.selected, false)
	records.refresh()
	_answer(_latest_id(), {"chain_fingerprint": "f", "layers": [], "counts": {}, "total": 5, "rows": [], "next_cursor": "c1"})
	records.next_page()
	_answer(_latest_id(), {"chain_fingerprint": "f", "layers": [], "counts": {}, "total": 5, "rows": [], "next_cursor": "c1"})
	check_contains(records.note, "repeated page cursor", "service fault is shown")
	check(records.next_cursor.is_empty(), "paging stops")
	_finish_files()

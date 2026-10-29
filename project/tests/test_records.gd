extends FileConflictsTestCase
## Synthetic protocol 1.9 shapes; no game data is used.


func test_capability_paging_progress_and_cancel() -> void:
	_open_files(8)
	var records: RecordsModel = RecordsModel.new(client)
	records.sync(manager.selected, false)
	check(not records.available(), "old service hidden")
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": ["records.index", "records.get", "records.cancel"]}
	check(records.available(), "all capabilities required")
	records.refresh()
	var index: int = _latest_id()
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("limit"), 100.0, "bounded page")
	transport.replies.append(JSON.stringify({"event": "records.progress", "id": index, "data": {"stage": "index", "done": 1, "total": 2}}))
	client.poll()
	check_contains(records.note, "1.0 / 2.0", "progress shown")
	records.cancel()
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("request"), float(index), "cancels original request")
	transport.replies.append(JSON.stringify({"id": index, "error": {"code": "EAWR-MODS-SVC-0009", "message": "cancelled"}}))
	client.poll()
	check(not records.pending, "cancelled build settles")
	records.refresh()
	_answer(_latest_id(), {"chain_fingerprint": "fixture", "layers": [], "counts": {"dropped": 1}, "total": 101, "rows": [{"id": "Unit", "type": "SpaceUnit", "category": "unit", "layers": ["base"]}], "next_cursor": "next"})
	records.next_page()
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("cursor"), "next", "opaque cursor")
	_answer(_latest_id(), {"chain_fingerprint": "fixture", "layers": [], "counts": {}, "total": 101, "rows": [], "next_cursor": null})
	check_equal(records.page, 1, "second page")
	records.previous_page()
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("cursor"), null, "first page cursor")
	_finish_files()


func test_node_values_and_duplicate_columns() -> void:
	var source: Dictionary = {"logical_path": "Data/XML/a.xml", "source_id": "loose", "layer_id": "mod", "line": 1, "column": 1}
	var first: Dictionary = {"source": source, "registry_order": 0, "definition_order": 0, "winner": false, "values": []}
	var second: Dictionary = {"source": source, "registry_order": 0, "definition_order": 1, "winner": true, "values": []}
	check(RecordsView._occurrence(first) != RecordsView._occurrence(second), "duplicate definitions have distinct columns")
	check_equal(RecordsView._node_text({"name": "Tag", "raw_text": "", "attributes": [], "children": [], "source": source}), "(empty)", "empty distinct")


func test_detail_table_uses_service_classification_and_nested_nodes() -> void:
	_open_files()
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": ["records.index", "records.get", "records.cancel"]}
	var screen: ManagerScreen = _files_screen()
	var view: RecordsView = screen.get_node("%Records") as RecordsView
	var source: Dictionary = {"logical_path": "Data/XML/a.xml", "source_id": "loose", "layer_id": "mod", "line": 1, "column": 1}
	var child: Dictionary = {"name": "Child", "raw_text": "nested", "attributes": [], "children": [], "source": source}
	var node: Dictionary = {"name": "Tag", "raw_text": "", "attributes": [], "children": [child], "source": source}
	var occurrence: Dictionary = {"object_id": "Unit", "source": source, "registry_order": 0, "definition_order": 0, "winner": true, "values": [node]}
	var inherited: Dictionary = occurrence.duplicate(true)
	inherited["object_id"] = "Base"
	inherited["definition_order"] = 1
	view.records.detail = {"chain_fingerprint": "fixture", "id": "Unit", "type": "SpaceUnit", "category": "unit", "variant_chain": ["Unit", "Base"], "tags": [{"tag": "Tag", "vanilla": [], "authored": [occurrence, inherited], "effective": [], "how": "dropped"}]}
	view.render()
	var table: Tree = view.get_node("%RecordTags") as Tree
	var row: TreeItem = table.get_root().get_first_child()
	check_equal(row.get_text(2), "> (empty)", "winner and empty are explicit")
	check_equal(row.get_text(4), "DROPPED", "classification is text")
	check_equal(row.get_first_child().get_text(0), "Child", "nested node is expandable")
	check_equal(table.columns, 5, "collapsed chain shows current type")
	(view.get_node("%RecordVariant") as CheckBox).button_pressed = true
	check_equal(table.columns, 6, "expanded chain adds the base type occurrence")
	screen.free()
	_finish_files()

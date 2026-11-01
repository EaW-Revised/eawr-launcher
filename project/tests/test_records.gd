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

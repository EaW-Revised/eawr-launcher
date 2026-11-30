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
	check_contains(records.note, "1 / 2", "progress shown as whole numbers")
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


## The service's JSON numbers parse as floats; the note and counts the player reads must not show "7378.0".
func test_counts_and_notes_are_whole_numbers() -> void:
	_open_files(8)
	var records: RecordsModel = RecordsModel.new(client)
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": ["records.index", "records.get", "records.cancel"]}
	records.sync(manager.selected, false)
	records.refresh()
	_answer(_latest_id(), {"chain_fingerprint": "fixture", "layers": [], "counts": {"own": 95370, "dropped": 1412}, "total": 7378,
		"rows": [], "next_cursor": "more"})
	check_equal(records.note, "Records: 7,378 objects indexed", "records note has no decimals")
	check_equal(CountText.whole(95370.0), "95370", "float count")
	check_equal(CountText.grouped(18204.0), "18,204", "grouped float")
	check_equal(CountText.grouped(999), "999", "small number")
	check_equal(CountText.whole(12), "12", "int count")
	check_equal(CountText.whole(null), "0", "missing count")
	_finish_files()


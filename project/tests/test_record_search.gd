extends FileConflictsTestCase
## Record search: filter requests follow the game repo's recorded records.jsonl filter sessions
## (copied unchanged). The recording has no filter+cancel and no selection exchange, so request ordering,
## cancel and selection are checked against a controlled fake service that only orders messages.

const CAPABILITIES: Array[String] = ["records.index", "records.get", "records.cancel"]
const LAYERS: Array[Dictionary] = [{"key": "base", "kind": "base", "priority": 1}, {"key": "mods:a", "kind": "mod", "priority": 0}]


func test_recorded_filter_sessions_drive_the_filter_requests() -> void:
	var sessions: Array[Dictionary] = _recorded_filter_sessions()
	check(sessions.size() >= 8, "recorded filter sessions present: %d" % sessions.size())
	var first_page: Dictionary = _recorded_first_page()
	_open_files(9)
	var records: RecordsModel = _records()
	records.refresh()
	check(not ManagerState.object(transport.sent.back()["params"]).has("filters"), "unfiltered request carries no filters")
	_answer(_latest_id(), first_page)
	check_equal(records.unfiltered_total, 3, "recorded unfiltered total")
	check_equal(records.matches_text(), "3 objects", "unfiltered counter")
	for session: Dictionary in sessions:
		var wanted: Dictionary = session["filters"]
		var answer: Dictionary = session["result"]
		records.set_filters(wanted)
		var params: Dictionary = ManagerState.object(transport.sent.back()["params"])
		check_equal(str(transport.sent.back()["method"]), "records.index", "filter change sends records.index")
		check_equal(ManagerState.object(params.get("filters")), RecordsModel.normalise_filters(wanted), "recorded filters sent: " + JSON.stringify(wanted))
		check_equal(params.get("cursor"), null, "cursor reset on filter change")
		_answer(_latest_id(), answer)
		check_equal(records.total, int(str(answer["total"])), "total follows the filter: " + JSON.stringify(wanted))
		check_equal(records.counts, ManagerState.object(answer["counts"]), "classification counts follow the filter")
		var ids: Array[String] = []
		for row: Dictionary in records.rows:
			ids.append(str(row["id"]))
		var recorded_ids: Array[String] = []
		for row: Dictionary in ManagerState.rows(answer["rows"]):
			recorded_ids.append(str(row["id"]))
		check_equal(ids, recorded_ids, "rows follow the filter")
		check_equal(records.matches_text(), "%d of 3 objects" % records.total, "N of M counter")
		check(not records.pending, "settled")
	records.clear_filters()
	check(not ManagerState.object(transport.sent.back()["params"]).has("filters"), "clearing sends no filters")
	_answer(_latest_id(), first_page)
	check_equal(records.matches_text(), "3 objects", "cleared counter")
	_finish_files()


## A filter set before the first unfiltered index returns must not make a filtered count read "indexed".
func test_note_says_counting_until_the_unfiltered_total_is_known() -> void:
	_open_files(9)
	var records: RecordsModel = _records()
	records.set_filters({"object": "a"})
	check_equal(str(transport.sent.back()["method"]), "records.index", "the filter went out before any unfiltered index")
	_answer(_latest_id(), {"chain_fingerprint": "fixture", "layers": [], "counts": {}, "total": 5, "rows": [], "next_cursor": "more"})
	check_equal(records.unfiltered_total, -1, "the unfiltered total is still unknown")
	check_equal(records.note, "Records: counting…", "a filtered count is not called indexed")
	records.clear_filters()
	_answer(_latest_id(), {"chain_fingerprint": "fixture", "layers": [], "counts": {}, "total": 18204, "rows": [], "next_cursor": "more"})
	check_equal(records.note, "Records: 18,204 objects indexed", "once the unfiltered count is known it is indexed")
	_finish_files()


func test_filter_change_cancels_the_running_request_and_waits_for_it() -> void:
	_open_files(9)
	var records: RecordsModel = _records()
	records.refresh()
	var running: int = _latest_id()
	records.set_filters({"object": "a"})
	check_equal(str(transport.sent.back()["method"]), "records.cancel", "running index cancelled first")
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("request"), float(running), "cancels the running request")
	check_equal(_count("records.index"), 1, "no second records request while one runs")
	records.set_filters({"object": "ab"})
	records.set_filters({"object": "abc", "dropped": true})
	check_equal(_count("records.cancel"), 1, "cancelled once")
	check_equal(_count("records.index"), 1, "still no second records request")
	transport.replies.append(JSON.stringify({"id": running, "error": {"code": "EAWR-MODS-SVC-0009", "message": "cancelled"}}))
	client.poll()
	check_equal(_count("records.index"), 2, "the newest filter is sent after the cancelled answer")
	var params: Dictionary = ManagerState.object(transport.sent.back()["params"])
	check_equal(ManagerState.object(params.get("filters")), {"object": "abc", "dropped": true}, "only the latest filter is sent")
	check(records.pending, "waiting for the new request")
	check(not records.note.contains("cancel"), "cancelled answer is handled silently")
	_finish_files()


func test_answer_of_a_superseded_request_is_ignored() -> void:
	_open_files(9)
	var records: RecordsModel = _records()
	records.refresh()
	var running: int = _latest_id()
	records.set_filters({"tag": "speed"})
	_answer(running, _first_page_stub(5))
	check_equal(_count("records.index"), 2, "new request follows the old answer")
	check_equal(records.total, 0, "stale rows are not shown")
	check(records.pending, "still waiting for the filtered answer")
	_answer(_latest_id(), _first_page_stub(1))
	check_equal(records.total, 1, "filtered answer shown")
	_finish_files()


func test_selection_stays_while_it_matches_and_detail_waits_its_turn() -> void:
	_open_files(9)
	var records: RecordsModel = _records()
	records.refresh()
	_answer(_latest_id(), _first_page_stub(2))
	records.select_record(records.rows[0])
	var get_id: int = _latest_id()
	check_equal(str(transport.sent.back()["method"]), "records.get", "detail requested")
	records.set_filters({"object": "unit"})
	check_equal(_count("records.index"), 1, "filter waits for the detail answer")
	_answer(get_id, {"id": "Unit0", "variant_chain": ["Unit0"], "tags": []})
	check_equal(_count("records.index"), 2, "filter sent after the detail answer")
	_answer(_latest_id(), _first_page_stub(1))
	check_equal(records.selected_key, "Unit0|game_objects", "still matching: stays selected")
	check_equal(str(records.detail.get("id")), "Unit0", "detail kept")
	check_equal(_count("records.get"), 1, "no new detail request")
	records.set_filters({"object": "other"})
	_answer(_latest_id(), {"chain_fingerprint": "f", "layers": [], "counts": {}, "total": 1, "rows": [{"id": "Other", "type": "T", "category": "game_objects", "layers": ["base"]}], "next_cursor": null})
	check(records.selected_key.is_empty() and records.detail.is_empty(), "no longer matching: selection cleared")
	_finish_files()


func test_paging_keeps_the_filter_and_the_empty_result_is_stated() -> void:
	_open_files(9)
	var screen: ManagerScreen = _files_screen()
	var view: RecordsView = screen.get_node("%Records") as RecordsView
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": CAPABILITIES}
	view.sync(false)
	var records: RecordsModel = view.records
	records.refresh()
	_answer(_latest_id(), {"chain_fingerprint": "f", "layers": LAYERS, "counts": {}, "total": 150, "rows": [{"id": "Unit0", "type": "T", "category": "game_objects", "layers": ["base"]}], "next_cursor": "p2"})
	var layer: OptionButton = view.get_node("%LayerFilter") as OptionButton
	check_equal(layer.item_count, 3, "pick-list: any layer plus the chain layers")
	check_equal(layer.get_item_text(1), "base", "chain layer listed")
	(view.get_node("%DroppedFilter") as CheckBox).button_pressed = true
	var params: Dictionary = ManagerState.object(transport.sent.back()["params"])
	check_equal(ManagerState.object(params.get("filters")), {"dropped": true}, "toggle applies at once")
	_answer(_latest_id(), {"chain_fingerprint": "f", "layers": LAYERS, "counts": {}, "total": 120, "rows": [{"id": "Unit0", "type": "T", "category": "game_objects", "layers": ["base"]}], "next_cursor": "q2"})
	check_equal((view.get_node("%RecordsMatches") as Label).text, "120 of 150 objects", "counter in the strip")
	records.next_page()
	params = ManagerState.object(transport.sent.back()["params"])
	check_equal(params.get("cursor"), "q2", "cursor bound to the filter")
	check_equal(ManagerState.object(params.get("filters")), {"dropped": true}, "paging keeps the filter")
	_answer(_latest_id(), {"chain_fingerprint": "f", "layers": LAYERS, "counts": {}, "total": 120, "rows": [], "next_cursor": null})
	layer.select(2)
	layer.item_selected.emit(2)
	params = ManagerState.object(transport.sent.back()["params"])
	check_equal(params.get("cursor"), null, "cursor reset when the filter changes")
	check_equal(ManagerState.object(params.get("filters")), {"changed_by_layer": "mods:a", "dropped": true}, "layer pick applied")
	_answer(_latest_id(), {"chain_fingerprint": "f", "layers": LAYERS, "counts": {}, "total": 0, "rows": [], "next_cursor": null})
	check_contains((view.get_node("%RecordsMatches") as Label).text, "No objects match", "empty-result text")
	view.clear_filters()
	check(not (view.get_node("%DroppedFilter") as CheckBox).button_pressed and layer.selected == 0, "clear resets the controls")
	check(not ManagerState.object(transport.sent.back()["params"]).has("filters"), "clear sends the unfiltered request")
	screen.free()
	_finish_files()


func test_typing_is_debounced_and_escape_clears() -> void:
	_open_files(9)
	var screen: ManagerScreen = _files_screen()
	var view: RecordsView = screen.get_node("%Records") as RecordsView
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": CAPABILITIES}
	view.sync(false)
	view.records.refresh()
	_answer(_latest_id(), _first_page_stub(2))
	var sent_before: int = transport.sent.size()
	var search: LineEdit = view.get_node("%ObjectSearch") as LineEdit
	check_equal(search.placeholder_text, "Object id…", "object placeholder")
	check_contains(search.tooltip_text, "Ctrl+F", "keyboard shortcut in tooltip")
	check_equal((view.get_node("%TagSearch") as LineEdit).placeholder_text, "Tag…", "tag placeholder")
	check_equal((view.get_node("%LayerFilter") as OptionButton).get_item_text(0), "All layers", "default layer wording")
	var delay: Timer = view.get_node("%FilterDelay") as Timer
	for text: String in ["u", "un", "uni"]:
		search.text = text
		search.text_changed.emit(text)
	check_equal(transport.sent.size(), sent_before, "no request per keystroke")
	check(not delay.is_stopped(), "debounce timer running")
	delay.timeout.emit()
	check_equal(transport.sent.size(), sent_before + 1, "one request after the pause")
	check_equal(ManagerState.object(ManagerState.object(transport.sent.back()["params"]).get("filters")), {"object": "uni"}, "final text sent")
	var escape: InputEventKey = InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	view._search_key(escape)
	check_equal(search.text, "", "Escape empties the search box")
	check_equal(str(transport.sent.back()["method"]), "records.cancel", "Escape cancels the running filtered request")
	transport.replies.append(JSON.stringify({"id": _index_id_before_cancel(), "error": {"code": "EAWR-MODS-SVC-0009", "message": "cancelled"}}))
	client.poll()
	check_equal(str(transport.sent.back()["method"]), "records.index", "the unfiltered request follows")
	check(not ManagerState.object(transport.sent.back()["params"]).has("filters"), "Escape sends no filters")
	var focus: InputEventKey = InputEventKey.new()
	focus.keycode = KEY_F
	focus.ctrl_pressed = true
	focus.pressed = true
	# The view sits in its tab's scroll page (v7 fix A).
	(view.get_parent().get_parent() as TabContainer).current_tab = view.get_parent().get_index()
	check(view.is_visible_in_tree(), "Records tab is showing")
	(view.get_node("%TagSearch") as LineEdit).grab_focus()
	check(not search.has_focus(), "object search not focused before Ctrl+F")
	view._unhandled_key_input(focus)
	check(search.has_focus(), "Ctrl+F focuses the object search")
	check_equal(search.accessibility_name, "Search by object id", "accessible label")
	screen.free()
	_finish_files()


func _index_id_before_cancel() -> int:
	for i: int in range(transport.sent.size() - 1, -1, -1):
		if str(transport.sent[i]["method"]) == "records.cancel":
			return int(str(ManagerState.object(transport.sent[i]["params"]).get("request")).to_float())
	return -1


func _records() -> RecordsModel:
	client.hello_result = {"protocol": {"major": 1, "minor": 9}, "capabilities": CAPABILITIES}
	var records: RecordsModel = RecordsModel.new(client)
	records.sync(manager.selected, false)
	return records


func _count(method: String) -> int:
	var total: int = 0
	for message: Dictionary in transport.sent:
		if str(message.get("method", "")) == method:
			total += 1
	return total


func _first_page_stub(total: int) -> Dictionary:
	var page_rows: Array[Dictionary] = []
	for i: int in total:
		page_rows.append({"id": "Unit%d" % i, "type": "SpaceUnit", "category": "game_objects", "layers": ["base"]})
	return {"chain_fingerprint": "f", "layers": [], "counts": {}, "total": total, "rows": page_rows, "next_cursor": null}


## The first recorded index page (3 objects, no filters).
func _recorded_first_page() -> Dictionary:
	var entries: Array[Dictionary] = _recorded("records")
	for i: int in entries.size():
		var message: Dictionary = ManagerState.object(entries[i].get("msg"))
		if str(entries[i].get("dir")) == "c2s" and str(message.get("method")) == "records.index":
			for j: int in range(i + 1, entries.size()):
				var answer: Dictionary = ManagerState.object(ManagerState.object(entries[j].get("msg")).get("result"))
				if answer.has("rows"):
					return answer
	return {}


## Recorded records.index requests that carry filters and no cursor, with their recorded answers.
func _recorded_filter_sessions() -> Array[Dictionary]:
	var sessions: Array[Dictionary] = []
	var entries: Array[Dictionary] = _recorded("records")
	for i: int in entries.size() - 1:
		var message: Dictionary = ManagerState.object(entries[i].get("msg"))
		if str(entries[i].get("dir")) != "c2s" or str(message.get("method")) != "records.index":
			continue
		var params: Dictionary = ManagerState.object(message.get("params"))
		var answer: Dictionary = ManagerState.object(ManagerState.object(entries[i + 1].get("msg")).get("result"))
		if params.has("filters") and not params.has("cursor") and answer.has("rows"):
			sessions.append({"filters": ManagerState.object(params["filters"]), "result": answer})
	return sessions


func _recorded(name: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for line: String in FileAccess.get_file_as_string("res://tests/transcripts/%s.jsonl" % name).split("\n", false):
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary:
			var entry: Dictionary = parsed
			entries.append(entry)
	return entries

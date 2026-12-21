extends TestCase
## ModsServiceClient against ReplayTransport: hello, version mismatch, errors, events, bad lines, timeouts.

const HELLO_TRANSCRIPT: String = "res://tests/transcripts/hello.jsonl"


func test_hello_ok() -> void:
	var transport: ReplayTransport = ReplayTransport.from_file(HELLO_TRANSCRIPT)
	check(not transport.is_draft, "hello.jsonl is recorded")
	var client: ModsServiceClient = ModsServiceClient.new(1)
	check(client.start(transport), "start succeeds")
	check_equal(client.state, ModsServiceClient.State.CONNECTING, "state before the answer")
	client.poll()
	check_equal(client.state, ModsServiceClient.State.READY, "state after hello")
	check(client.has_capability("shutdown"), "capabilities come from the hello result")
	check_equal(str(client.hello_result.get("game_release")), "0.0.0", "normalised game release")
	client.shutdown()
	check_equal(client.state, ModsServiceClient.State.CLOSED, "state after shutdown")
	check(transport.is_finished(), "shutdown was sent as the transcript expects: " + transport.last_error())


func test_request_before_ready_is_refused() -> void:
	var client: ModsServiceClient = ModsServiceClient.new(1)
	check_equal(client.request("mods.discover"), -1, "no request before start")
	client.start(_replay([_hello_c2s(1)]))
	check_equal(client.request("mods.discover"), -1, "no request before hello answered")


func test_protocol_major_mismatch_newer_service() -> void:
	var service_hello: Dictionary = _hello_result(2, 0)
	var client: ModsServiceClient = _started([
		_hello_c2s(1),
		_s2c({"id": 1, "error": {"code": "EAWR-MODS-SVC-0006", "message": "protocol 1 not supported",
			"data": service_hello}}),
	])
	client.poll()
	check_equal(client.state, ModsServiceClient.State.INCOMPATIBLE, "state")
	check_equal(client.error_code, ServiceProtocol.ERR_PROTOCOL_MISMATCH, "error code")
	check_contains(client.error_message, "needs a newer launcher", "message")
	check_equal(client.request("hello"), -1, "no requests once incompatible")


func test_protocol_major_mismatch_older_service() -> void:
	var client: ModsServiceClient = _started([
		_hello_c2s(1),
		_s2c({"id": 1, "result": _hello_result(0, 9)}),
	])
	client.poll()
	check_equal(client.state, ModsServiceClient.State.INCOMPATIBLE, "a 0.x result is refused by the launcher too")
	check_contains(client.error_message, "needs a newer EAWR", "message")


func test_protocol_minor_zero_requires_newer_eawr() -> void:
	for rejected: bool in [false, true]:
		var response: Dictionary = {"id": 1, "result": _hello_result(1, 0)}
		if rejected:
			response = {"id": 1, "error": {"code": "EAWR-MODS-SVC-0006", "message": "unsupported",
				"data": _hello_result(1, 0)}}
		var client: ModsServiceClient = _started([_hello_c2s(1), _s2c(response)])
		client.poll()
		check_equal(client.state, ModsServiceClient.State.INCOMPATIBLE, "1.0 is incompatible")
		check_contains(client.error_message, "needs a newer EAWR", "actionable message")


## "Try again": the same transport opens again, the old error is gone and the second hello connects.
func test_restart_after_a_failure_connects_again() -> void:
	var client: ModsServiceClient = _started([
		_hello_c2s(1),
		_s2c({"id": 1, "error": {"code": "EAWR-MODS-SVC-0005", "message": "not yet"}}),
		_hello_c2s(2),
		_s2c({"id": 2, "result": {"protocol": {"major": 1, "minor": 17}, "capabilities": []}}),
	])
	check(not client.restart(), "nothing to restart while connecting")
	client.poll()
	check_equal(client.state, ModsServiceClient.State.FAILED, "state")
	check(client.restart(), "restart sends hello again")
	check_equal(client.error_code, "", "old error cleared")
	client.poll()
	check_equal(client.state, ModsServiceClient.State.READY, "connected")


func test_hello_error_without_version_fails() -> void:
	var client: ModsServiceClient = _started([
		_hello_c2s(1),
		_s2c({"id": 1, "error": {"code": "EAWR-MODS-SVC-0005", "message": "client missing"}}),
	])
	client.poll()
	check_equal(client.state, ModsServiceClient.State.FAILED, "state")
	check_equal(client.error_code, "EAWR-MODS-SVC-0005", "the service's code is kept")


func test_error_response() -> void:
	var client: ModsServiceClient = _ready_client([
		_c2s({"id": 2, "method": "nope", "params": {}}),
		_s2c({"id": 2, "error": {"code": "EAWR-MODS-SVC-0004", "message": "unknown method"}}),
	])
	var failures: Array[String] = []
	client.request_failed.connect(func(id: int, method: String, code: String, _message: String, _data: Dictionary) -> void:
		failures.append("%d %s %s" % [id, method, code]))
	var id: int = client.request("nope")
	client.poll()
	check_equal(id, 2, "request id")
	check_equal(failures, ["2 nope EAWR-MODS-SVC-0004"] as Array[String], "request_failed")
	check_equal(client.state, ModsServiceClient.State.READY, "an error response keeps the session open")


func test_progress_events_then_response() -> void:
	var client: ModsServiceClient = _ready_client([
		_c2s({"id": 2, "method": "loadcheck.start", "params": {"profile": "p1"}}),
		_s2c({"event": "loadcheck.progress", "id": 2, "data": {"stage": "catalog", "done": 1, "total": 2}}),
		_s2c({"event": "loadcheck.progress", "id": 2, "data": {"stage": "catalog", "done": 2, "total": 2}}),
		_s2c({"id": 2, "result": {"warnings": 3}}),
	])
	var seen: Array[String] = []
	client.event_received.connect(func(id: int, event_name: String, data: Dictionary) -> void:
		seen.append("%d %s %d" % [id, event_name, data.get("done")]))
	client.response_received.connect(func(id: int, method: String, result: Dictionary) -> void:
		seen.append("%d %s %d" % [id, method, result.get("warnings")]))
	client.request("loadcheck.start", {"profile": "p1"})
	client.poll()
	var expected: Array[String] = ["2 loadcheck.progress 1", "2 loadcheck.progress 2", "2 loadcheck.start 3"]
	check_equal(seen, expected, "order")
	check_equal(client.pending_count(), 0, "nothing left open")


func test_responses_matched_by_id_not_order() -> void:
	var client: ModsServiceClient = _ready_client([
		_c2s({"id": 2, "method": "loadcheck.start", "params": {}}),
		_c2s({"id": 3, "method": "profile.list", "params": {}}),
		_s2c({"id": 3, "result": {"profiles": [], "next_cursor": null}}),
		_s2c({"id": 2, "result": {"warnings": 0}}),
	])
	var seen: Array[String] = []
	client.response_received.connect(func(id: int, method: String, _result: Dictionary) -> void:
		seen.append("%d %s" % [id, method]))
	client.request("loadcheck.start")
	client.request("profile.list")
	client.poll()
	check_equal(seen, ["3 profile.list", "2 loadcheck.start"] as Array[String], "responses")


func test_malformed_line_fails_the_session() -> void:
	var client: ModsServiceClient = _ready_client([
		_c2s({"id": 2, "method": "profile.list", "params": {}}),
		{"dir": "s2c", "raw": "this is not json"},
	])
	var codes: Array[String] = []
	client.request_failed.connect(func(_id: int, _method: String, code: String, _message: String, _data: Dictionary) -> void:
		codes.append(code))
	client.request("profile.list")
	client.poll()
	check_equal(client.state, ModsServiceClient.State.FAILED, "state")
	check_equal(client.error_code, ServiceProtocol.ERR_MALFORMED_LINE, "error code")
	check_equal(codes, [ServiceProtocol.ERR_MALFORMED_LINE] as Array[String], "the open request failed")


func test_unattributed_service_error_keeps_session() -> void:
	var client: ModsServiceClient = _ready_client([
		_c2s({"id": 2, "method": "profile.list", "params": {}}),
		_s2c({"id": null, "error": {"code": "EAWR-MODS-SVC-0001", "message": "malformed line"}}),
		_s2c({"id": 2, "result": {"profiles": [], "next_cursor": null}}),
	])
	var reports: Array[String] = []
	client.service_reported.connect(func(code: String, _message: String) -> void: reports.append(code))
	client.request("profile.list")
	client.poll()
	check_equal(reports, ["EAWR-MODS-SVC-0001"] as Array[String], "service_reported")
	check_equal(client.state, ModsServiceClient.State.READY, "state")
	check_equal(client.pending_count(), 0, "the request still got its answer")


func test_request_timeout() -> void:
	var now: Array[int] = [1000]
	var client: ModsServiceClient = ModsServiceClient.new(1)
	client.clock = func() -> int: return now[0]
	client.timeout_msec = 500
	client.start(_replay([_hello_c2s(1), _s2c({"id": 1, "result": _hello_result(1, 1)}),
		_c2s({"id": 2, "method": "profile.list", "params": {}})]))
	client.poll()
	var codes: Array[String] = []
	client.request_failed.connect(func(_id: int, _method: String, code: String, _message: String, _data: Dictionary) -> void:
		codes.append(code))
	client.request("profile.list")
	now[0] = 1499
	client.poll()
	check_equal(codes.size(), 0, "not yet overdue")
	now[0] = 1500
	client.poll()
	check_equal(codes, [ServiceProtocol.ERR_TIMEOUT] as Array[String], "timed out")
	check_equal(client.state, ModsServiceClient.State.READY, "a late request does not end the session")


func test_progress_event_renews_deadline() -> void:
	var now: Array[int] = [0]
	var client: ModsServiceClient = ModsServiceClient.new(1)
	client.clock = func() -> int: return now[0]
	client.timeout_msec = 100
	var transport: ReplayTransport = _replay([_hello_c2s(1), _s2c({"id": 1, "result": _hello_result(1, 1)}),
		_c2s({"id": 2, "method": "loadcheck.start", "params": {}}),
		_s2c({"event": "loadcheck.progress", "id": 2, "data": {}})])
	client.start(transport)
	client.poll()
	client.request("loadcheck.start")
	now[0] = 90
	client.poll()
	now[0] = 150
	client.poll()
	check_equal(client.pending_count(), 1, "the event at 90 moved the deadline to 190")


func test_hello_timeout_fails_session() -> void:
	var now: Array[int] = [0]
	var client: ModsServiceClient = ModsServiceClient.new(1)
	client.clock = func() -> int: return now[0]
	client.start(_replay([_hello_c2s(1)]))
	now[0] = client.timeout_msec
	client.poll()
	check_equal(client.state, ModsServiceClient.State.FAILED, "state")
	check_equal(client.error_code, ServiceProtocol.ERR_TIMEOUT, "error code")


func test_transcript_mismatch_closes_transport() -> void:
	var client: ModsServiceClient = _ready_client([_c2s({"id": 2, "method": "profile.list", "params": {}})])
	client.request("mods.discover")
	client.poll()
	check_equal(client.state, ModsServiceClient.State.FAILED, "state")
	check_equal(client.error_code, ServiceProtocol.ERR_TRANSPORT_CLOSED, "error code")
	check_contains(client.error_message, "differs", "the mismatch is named")


# Helpers


func _ready_client(after_hello: Array[Dictionary]) -> ModsServiceClient:
	var entries: Array[Dictionary] = [_hello_c2s(1), _s2c({"id": 1, "result": _hello_result(1, 1)})]
	entries.append_array(after_hello)
	var client: ModsServiceClient = _started(entries)
	client.poll()
	check_equal(client.state, ModsServiceClient.State.READY, "helper: hello accepted")
	return client


func _started(entries: Array[Dictionary]) -> ModsServiceClient:
	var client: ModsServiceClient = ModsServiceClient.new(1)
	check(client.start(_replay(entries)), "helper: start")
	return client


static func _replay(entries: Array[Dictionary]) -> ReplayTransport:
	var lines: PackedStringArray = PackedStringArray()
	for entry: Dictionary in entries:
		lines.append(JSON.stringify(entry))
	return ReplayTransport.new(lines)


static func _hello_c2s(id: int) -> Dictionary:
	return _c2s({"id": id, "method": "hello", "params": {
		"client": "eawr-launcher", "client_version": "ignored", "protocol": {"major": 1, "min_minor": 1}}})


static func _hello_result(major: int, minor: int) -> Dictionary:
	return {"protocol": {"major": major, "minor": minor}, "service_version": "0.1.0",
		"engine_build": "test", "game_release": "0.1.0", "capabilities": ["hello", "shutdown"]}


static func _c2s(msg: Dictionary) -> Dictionary:
	return {"dir": "c2s", "msg": msg}


static func _s2c(msg: Dictionary) -> Dictionary:
	return {"dir": "s2c", "msg": msg}


func test_current_launcher_requires_protocol_1_17() -> void:
	var client: ModsServiceClient = ModsServiceClient.new()
	var entries: Array[Dictionary] = [_c2s({"id": 1, "method": "hello", "params": {"client": "eawr-launcher", "client_version": "ignored", "protocol": {"major": 1, "min_minor": 17}}}), _s2c({"id": 1, "result": _hello_result(1, 16)})]
	check(client.start(_replay(entries)), "hello starts")
	client.poll()
	check_equal(client.state, ModsServiceClient.State.INCOMPATIBLE, "older service is refused")

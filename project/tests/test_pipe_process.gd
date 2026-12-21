extends TestCase
## PipeTransport against a real child process: tests/stub_service.py run by the Python interpreter in the
## environment variable EAWR_TEST_PYTHON (tools/run_tests.py sets it). Proves spawn, stdout and stderr
## draining, framing, the client round trip and that close() returns at once while the child still exits.

const STUB: String = "res://tests/stub_service.py"
const WAIT_MSEC: int = 15000
## read_lines() and close() run on the main thread every frame; they must not wait for the child.
const NON_BLOCKING_MSEC: int = 100


func test_hello_round_trip_stderr_drain_and_shutdown() -> void:
	var transport: PipeTransport = _stub("serve")
	if transport == null:
		return
	var client: ModsServiceClient = ModsServiceClient.new(1)
	client.timeout_msec = WAIT_MSEC
	check(client.start(transport), "the stub starts: " + transport.last_error())
	var pid: int = transport._pid
	check(_poll_until(client, ModsServiceClient.State.READY), "hello answered: %s %s" % [
		client.error_code, client.error_message])
	check_equal(str(client.hello_result.get("engine_build")), "0.0.0+stub", "hello result from the stub")
	if HostPlatform.posix():
		OS.delay_msec(250)
		check(transport.is_open(), "tracked process remains alive after hello")
	check(transport.stderr_tail().size() > 0, "stderr was drained (256 KiB before the hello answer)")
	var started: int = Time.get_ticks_msec()
	transport.read_lines()
	check(Time.get_ticks_msec() - started < NON_BLOCKING_MSEC, "read_lines with nothing to read does not wait")

	var codes: Array[String] = []
	client.request_failed.connect(func(_id: int, _method: String, code: String, _message: String, _data: Dictionary) -> void:
		codes.append(code))
	client.request("nope")
	var deadline: int = Time.get_ticks_msec() + WAIT_MSEC
	while codes.is_empty() and Time.get_ticks_msec() < deadline:
		client.poll()
		OS.delay_msec(10)
	check_equal(codes, ["EAWR-MODS-SVC-0004"] as Array[String], "error response over the pipe")

	started = Time.get_ticks_msec()
	client.shutdown()
	check(Time.get_ticks_msec() - started < NON_BLOCKING_MSEC, "shutdown/close returns without waiting")
	deadline = Time.get_ticks_msec() + WAIT_MSEC
	while OS.is_process_running(pid) and Time.get_ticks_msec() < deadline:
		PipeTransport.reap_exited()
		OS.delay_msec(10)
	check(not OS.is_process_running(pid), "the stub exited after shutdown")
	check_equal(PipeTransport.reap_exited(), 0, "nothing left to reap")


func test_child_exiting_early_fails_with_its_log_line() -> void:
	var transport: PipeTransport = _stub("exit-early")
	if transport == null:
		return
	var client: ModsServiceClient = ModsServiceClient.new(1)
	client.timeout_msec = WAIT_MSEC
	client.start(transport)
	check(_poll_until(client, ModsServiceClient.State.FAILED), "the session fails")
	check_equal(client.error_code, ServiceProtocol.ERR_TRANSPORT_CLOSED, "error code")
	check_contains(client.error_message, "exiting before hello", "the service's last log line is shown")


## "Try again" after the service died: a new process on the same transport, without the dead one's log.
func test_restart_after_the_service_died() -> void:
	var transport: PipeTransport = _stub("serve")
	if transport == null:
		return
	var client: ModsServiceClient = ModsServiceClient.new(1)
	client.timeout_msec = WAIT_MSEC
	client.start(transport)
	check(_poll_until(client, ModsServiceClient.State.READY), "first hello")
	var first: int = transport._pid
	client.request("die")
	check(_poll_until(client, ModsServiceClient.State.FAILED), "the death is noticed")
	check_equal(client.error_code, ServiceProtocol.ERR_TRANSPORT_CLOSED, "error code")
	check(client.restart(), "restart: " + transport.last_error())
	check(transport.stderr_tail().is_empty() and transport.last_error().is_empty(), "nothing left of the dead process")
	check(_poll_until(client, ModsServiceClient.State.READY), "second hello")
	check(transport._pid != first, "a new process")
	client.shutdown()


func _stub(mode: String) -> PipeTransport:
	var python: String = OS.get_environment("EAWR_TEST_PYTHON")
	if not check(not python.is_empty(), "EAWR_TEST_PYTHON is set (run through tools/run_tests.py)"):
		return null
	return PipeTransport.new(python, PackedStringArray([ProjectSettings.globalize_path(STUB), mode]))


func _poll_until(client: ModsServiceClient, wanted: ModsServiceClient.State) -> bool:
	var deadline: int = Time.get_ticks_msec() + WAIT_MSEC
	while client.state != wanted and Time.get_ticks_msec() < deadline:
		client.poll()
		OS.delay_msec(10)
	return client.state == wanted

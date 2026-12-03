extends TestCase
## PipeTransport parts that need no real service: a missing executable and line framing.


func test_missing_executable_does_not_open() -> void:
	var transport: PipeTransport = PipeTransport.new("res://tests/no-such-service.exe")
	check(not transport.open(), "open fails")
	check(not transport.is_open(), "not open")
	check_contains(transport.last_error(), "not found", "error")
	transport.close()


func test_client_reports_service_not_found() -> void:
	var client: ModsServiceClient = ModsServiceClient.new(1)
	check(not client.start(PipeTransport.new("res://tests/no-such-service.exe")), "start fails")
	check_equal(client.state, ModsServiceClient.State.FAILED, "state")
	check_equal(client.error_code, ServiceProtocol.ERR_SERVICE_NOT_FOUND, "error code")


func test_lines_are_split_on_newline_and_carriage_return_dropped() -> void:
	var transport: PipeTransport = PipeTransport.new("unused")
	transport._pending = "{\"a\":1}\r\n{\"b\":2}\n{\"c\"".to_utf8_buffer()
	var lines: PackedStringArray = transport._take_lines(true)
	check_equal(lines, PackedStringArray(["{\"a\":1}", "{\"b\":2}"]), "complete lines")
	check_equal(transport._pending.get_string_from_utf8(), "{\"c\"", "the partial line stays buffered")
	transport._pending.append_array(":3}\n".to_utf8_buffer())
	check_equal(transport._take_lines(true), PackedStringArray(["{\"c\":3}"]), "completed later")

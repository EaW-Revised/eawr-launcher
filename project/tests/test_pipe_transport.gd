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


func test_linux_close_stops_service_group() -> void:
	if OS.get_name() != "Linux":
		return
	var script: String = ProjectSettings.globalize_path("user://test-service-process.sh")
	var file: FileAccess = FileAccess.open(script, FileAccess.WRITE)
	file.store_string("#!/bin/sh\nsleep 30 &\necho $! > \"$0.child\"\nwait\n")
	file.close()
	FileAccess.set_unix_permissions(script, 448)
	var transport: PipeTransport = PipeTransport.new(script)
	check(transport.open(), "service started")
	var child_file: String = script + ".child"
	for attempt: int in 20:
		if FileAccess.file_exists(child_file):
			break
		OS.delay_msec(50)
	var child: int = int(FileAccess.get_file_as_string(child_file).strip_edges())
	check(child > 0, "service spawned a descendant")
	transport.close()
	for attempt: int in 40:
		if child <= 0 or not OS.is_process_running(child):
			break
		OS.delay_msec(50)
	check(child > 0 and not OS.is_process_running(child), "service descendant exits on close")
	DirAccess.remove_absolute(child_file)
	DirAccess.remove_absolute(script)

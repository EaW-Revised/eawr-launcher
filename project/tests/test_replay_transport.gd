extends TestCase
## ReplayTransport on its own: recorded c2s lines that are not objects ("raw") or over the limit
## ("oversize_bytes"), id remapping and id: null passing through.


func test_raw_c2s_entry_matches_the_same_text_only() -> void:
	var entries: Array[Dictionary] = [
		{"dir": "c2s", "raw": "not json"},
		{"dir": "s2c", "msg": {"id": null, "error": {"code": "EAWR-MODS-SVC-0001", "message": "malformed line"}}},
	]
	var transport: ReplayTransport = _replay(entries)
	check(transport.open(), "opens")
	check(transport.send_line("not json"), "the recorded text matches")
	var lines: PackedStringArray = transport.read_lines()
	check_equal(lines.size(), 1, "the reply follows")
	check_contains(lines[0], "\"id\":null", "id null is passed through unchanged")
	var other: ReplayTransport = _replay(entries)
	other.open()
	check(not other.send_line("other text"), "different text is a mismatch")
	check_contains(other.last_error(), "differs", "mismatch reported")


func test_oversize_c2s_entry_matches_the_byte_count_only() -> void:
	var entries: Array[Dictionary] = [{"dir": "c2s", "oversize_bytes": 5}]
	var transport: ReplayTransport = _replay(entries)
	transport.open()
	check(transport.send_line("12345"), "a line of the recorded size matches")
	check(transport.is_finished(), "entry consumed")
	var other: ReplayTransport = _replay(entries)
	other.open()
	check(not other.send_line("1234"), "another size is a mismatch")


func test_reply_ids_follow_the_client() -> void:
	var transport: ReplayTransport = _replay([
		{"dir": "c2s", "msg": {"id": 7, "method": "profile.list", "params": {}}},
		{"dir": "s2c", "msg": {"event": "x", "id": 7, "data": {}}},
		{"dir": "s2c", "msg": {"id": 7, "result": {}}},
	])
	transport.open()
	check(transport.send_line(JSON.stringify({"id": 42, "method": "profile.list", "params": {}})), "matches")
	var lines: PackedStringArray = transport.read_lines()
	check_equal(lines.size(), 2, "event and response")
	for line: String in lines:
		check_contains(line, "\"id\":42", "transcript id 7 became the client's 42")


static func _replay(entries: Array[Dictionary]) -> ReplayTransport:
	var lines: PackedStringArray = PackedStringArray()
	for entry: Dictionary in entries:
		lines.append(JSON.stringify(entry))
	return ReplayTransport.new(lines)

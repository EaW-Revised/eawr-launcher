class_name ReplayTransport
extends ServiceTransport
## Fake service: replays a recorded *.jsonl transcript instead of running eawr_mods_service.
##
## Each transcript line is {"dir": "c2s"|"s2c"|"meta", "msg": {...}}. When the client sends a line,
## it must equal the next c2s entry, ignoring the request id and the client's own version string;
## the s2c entries that follow are then returned with the transcript's ids replaced by the client's.
## A c2s entry may record a line that is not an object as "raw": "<text>" or a line over the limit as
## "oversize_bytes": <n> (protocol document, section 9); the sent line must then be that text or size.
## Launcher tests may also give an s2c entry "raw": "<text>" to send a line verbatim.
## A mismatch closes the transport and last_error() says which entry differed.

var is_draft: bool = false
var _entries: Array[Dictionary] = []
var _cursor: int = 0
var _outbox: PackedStringArray = PackedStringArray()
var _id_map: Dictionary = {}
var _open: bool = false
var _error: String = ""
## The historical hello floor in a recording may differ from today's client floor.
## Opt in only when replaying a compatible recorded session; other params stay strict.
var normalise_hello_floor: bool = false


## lines are the transcript's lines; blank lines are skipped.
func _init(lines: PackedStringArray) -> void:
	for index: int in lines.size():
		var text: String = lines[index].strip_edges()
		if text.is_empty():
			continue
		var parsed: Variant = ServiceProtocol.parse_line(text)
		if not parsed is Dictionary:
			_error = "transcript line %d is not a JSON object" % (index + 1)
			return
		var entry: Dictionary = parsed
		var direction: String = str(entry.get("dir", ""))
		if direction == "meta":
			var meta: Variant = entry.get("msg", {})
			if meta is Dictionary:
				var meta_dict: Dictionary = meta
				is_draft = meta_dict.get("draft", false) == true
			continue
		if direction != "c2s" and direction != "s2c":
			_error = "transcript line %d has no valid dir" % (index + 1)
			return
		_entries.append(entry)


static func from_file(path: String) -> ReplayTransport:
	var text: String = FileAccess.get_file_as_string(path)
	if text.is_empty():
		var empty: ReplayTransport = ReplayTransport.new(PackedStringArray())
		empty._error = "transcript not found or empty: %s" % path.get_file()
		return empty
	var replay: ReplayTransport = ReplayTransport.new(text.split("\n"))
	replay.normalise_hello_floor = true
	return replay


func has_recorded_method(method: String) -> bool:
	for entry: Dictionary in _entries:
		if str(entry.get("dir")) == "c2s":
			var value: Variant = entry.get("msg")
			var message: Dictionary = value if value is Dictionary else {}
			if str(message.get("method")) == method:
				return true
	return false


func open() -> bool:
	if not _error.is_empty():
		return false
	_open = true
	_queue_replies()
	return true


func send_line(line: String) -> bool:
	if not _open:
		return false
	if _cursor >= _entries.size() or str(_entries[_cursor].get("dir")) != "c2s":
		return _fail("client sent a line the transcript does not expect: %s" % line.left(200))
	var recorded: Dictionary = _entries[_cursor]
	if recorded.has("raw") or recorded.has("oversize_bytes"):
		var size_value: Variant = recorded.get("oversize_bytes", -1)
		var same: bool = line.to_utf8_buffer().size() == _as_id(size_value)
		if recorded.has("raw"):
			same = line == str(recorded.get("raw"))
		if not same:
			return _fail("transcript entry %d differs: sent %s" % [_cursor + 1, line.left(200)])
		_cursor += 1
		_queue_replies()
		return true
	var sent: Variant = ServiceProtocol.parse_line(line)
	var expected: Variant = _entries[_cursor].get("msg")
	if not sent is Dictionary or not expected is Dictionary:
		return _fail("transcript entry %d: sent line is not a JSON object" % (_cursor + 1))
	var sent_dict: Dictionary = sent
	var expected_dict: Dictionary = expected
	expected_dict = expected_dict.duplicate(true)
	# Cancel references an earlier request inside params, in addition to its own envelope id.
	if str(expected_dict.get("method", "")) == "loadcheck.cancel":
		var params: Dictionary = expected_dict.get("params", {})
		var request_id: int = _as_id(params.get("request"))
		if _id_map.has(request_id):
			params["request"] = _id_map[request_id]
	if _normalised(sent_dict) != _normalised(expected_dict):
		return _fail("transcript entry %d differs: sent %s, expected %s" % [
			_cursor + 1, _normalised(sent_dict), _normalised(expected_dict)])
	if expected_dict.has("id") and sent_dict.has("id"):
		_id_map[_as_id(expected_dict["id"])] = _as_id(sent_dict["id"])
	_cursor += 1
	_queue_replies()
	return true


func read_lines() -> PackedStringArray:
	var lines: PackedStringArray = _outbox
	_outbox = PackedStringArray()
	return lines


func is_open() -> bool:
	return _open


func close() -> void:
	_open = false


func last_error() -> String:
	return _error


## True once every transcript entry has been sent or matched.
func is_finished() -> bool:
	return _cursor >= _entries.size()


func _queue_replies() -> void:
	while _cursor < _entries.size() and str(_entries[_cursor].get("dir")) == "s2c":
		var entry: Dictionary = _entries[_cursor]
		_cursor += 1
		if entry.has("raw"):
			_outbox.append(str(entry["raw"]))
			continue
		var msg_value: Variant = entry.get("msg")
		if not msg_value is Dictionary:
			_fail("transcript entry %d has no msg object" % _cursor)
			return
		var msg: Dictionary = msg_value
		var reply: Dictionary = msg.duplicate(true)
		var reply_id: Variant = reply.get("id")
		if reply_id is int or reply_id is float:
			var transcript_id: int = _as_id(reply["id"])
			var client_id: int = _id_map.get(transcript_id, transcript_id)
			reply["id"] = client_id
		_outbox.append(JSON.stringify(reply))


func _fail(message: String) -> bool:
	_error = message
	_open = false
	return false


func _normalised(message: Dictionary) -> String:
	var copy: Dictionary = message.duplicate(true)
	copy.erase("id")
	var params_value: Variant = copy.get("params")
	if params_value is Dictionary:
		var params: Dictionary = params_value
		if str(copy.get("method", "")) == "loadcheck.cancel":
			params["request"] = _as_id(params.get("request"))
		params.erase("client_version")
		if normalise_hello_floor and str(copy.get("method")) == "hello":
			var value: Variant = params.get("protocol")
			var protocol: Dictionary = value if value is Dictionary else {}
			protocol.erase("min_minor")
	return JSON.stringify(copy, "", true)


## Ids are integers; JSON numbers arrive as float. Anything else gives -1.
static func _as_id(value: Variant) -> int:
	if value is int:
		var whole: int = value
		return whole
	if value is float:
		var number: float = value
		if number == floorf(number) and number >= 0.0:
			return int(number)
	return -1

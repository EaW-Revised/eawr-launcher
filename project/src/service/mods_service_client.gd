class_name ModsServiceClient
extends RefCounted
## Client of eawr_mods_service (eawr-mods-protocol 1.x) over a ServiceTransport.
##
## start() sends hello; every other request waits until the client is READY. Responses are matched
## to requests by id, progress events arrive as event_received, and each request has a deadline
## that a progress event for it renews. Call poll() regularly (the main scene does it every frame).
## The client only moves finished rows; it never computes what the service owns.
## Wire format: docs/mods-service-protocol.md in the game repository (eawr-mods-protocol 1.x).

signal state_changed(new_state: State)
signal response_received(id: int, method: String, result: Dictionary)
signal request_failed(id: int, method: String, code: String, message: String, data: Dictionary)
signal event_received(id: int, event_name: String, data: Dictionary)
## The service rejected a line it could not tie to a request (error with "id": null).
signal service_reported(code: String, message: String)

enum State { IDLE, CONNECTING, READY, INCOMPATIBLE, FAILED, CLOSED }

var minimum_minor: int = ServiceProtocol.PROTOCOL_MIN_MINOR


func _init(minimum: int = ServiceProtocol.PROTOCOL_MIN_MINOR) -> void:
	minimum_minor = minimum


var state: State = State.IDLE
## The hello result once READY: protocol, service_version, engine_build, game_release, capabilities.
var hello_result: Dictionary = {}
var error_code: String = ""
var error_message: String = ""
var timeout_msec: int = ServiceProtocol.DEFAULT_TIMEOUT_MSEC
## Lines whose id matched no open request; they are dropped.
var unmatched_count: int = 0
## Returns the current time in milliseconds. Tests replace it; empty means Time.get_ticks_msec().
var clock: Callable = Callable()

var _transport: ServiceTransport = null
var _next_id: int = 1
var _hello_id: int = -1
## id -> {"method": String, "deadline": int, "timeout": int}
var _pending: Dictionary = {}


## Opens the transport and sends hello. Returns false when the transport could not open.
func start(transport: ServiceTransport) -> bool:
	_transport = transport
	_set_state(State.CONNECTING)
	if not transport.open():
		_fail(ServiceProtocol.ERR_SERVICE_NOT_FOUND, transport.last_error())
		return false
	var params: Dictionary = {
		"client": ServiceProtocol.CLIENT_NAME,
		"client_version": ServiceProtocol.client_version(),
		"protocol": {"major": ServiceProtocol.PROTOCOL_MAJOR, "min_minor": minimum_minor},
	}
	_hello_id = _send("hello", params, timeout_msec)
	return _hello_id > 0


## Starts the same transport again after a failure ("Try again").
func restart() -> bool:
	if state != State.FAILED:
		return false
	error_code = ""
	error_message = ""
	hello_result = {}
	return start(_transport)


## Sends a request and returns its id, or -1 when the client is not READY or the line is too long.
## timeout == -1 disables the deadline for cancellable background work; 0 uses timeout_msec.
func request(method: String, params: Dictionary = {}, timeout: int = 0) -> int:
	if state != State.READY:
		return -1
	return _send(method, params, timeout if timeout != 0 else timeout_msec)


## Reads the last game-written notes for a saved profile when supported.
func read_load_notes(profile: String) -> int:
	if not has_capability("loadnotes.read") or profile.is_empty():
		return -1
	return request("loadnotes.read", {"profile": profile})


## Reads what the service sent, dispatches it and expires overdue requests.
func poll() -> void:
	if _transport == null or not (state == State.CONNECTING or state == State.READY):
		return
	for line: String in _transport.read_lines():
		_handle_line(line)
		if state != State.CONNECTING and state != State.READY:
			return
	if not _transport.is_open():
		# Lines the service wrote just before it exited (its last answer, its last log line) still count.
		for line: String in _transport.read_lines():
			_handle_line(line)
			if state != State.CONNECTING and state != State.READY:
				return
		var reason: String = _transport.last_error()
		if reason.is_empty():
			reason = "the service stopped"
		var hint: String = _transport.diagnostics()
		_fail(ServiceProtocol.ERR_TRANSPORT_CLOSED, reason if hint.is_empty() else "%s (%s)" % [reason, hint])
		return
	_expire(_now())


## Ends the session: open requests fail with ERR_TRANSPORT_CLOSED, the service is asked to exit
## (the shutdown method when it has one; closing its stdin ends it in any case) and the transport closes.
func shutdown() -> void:
	if state == State.CLOSED:
		return
	_fail_pending(ServiceProtocol.ERR_TRANSPORT_CLOSED, "the launcher closed the connection")
	if state == State.READY and has_capability("shutdown"):
		_transport.send_line(JSON.stringify({"id": _next_id, "method": "shutdown", "params": {}}))
		_next_id += 1
	_close_transport()
	_set_state(State.CLOSED)


func pending_count() -> int:
	return _pending.size()


## Methods of the open requests (for the idle diagnostic line).
func pending_methods() -> PackedStringArray:
	var methods: PackedStringArray = PackedStringArray()
	for id: Variant in _pending:
		var entry: Dictionary = _pending[id]
		methods.append(str(entry.get("method", "")))
	return methods


func has_capability(method: String) -> bool:
	var capabilities: Variant = hello_result.get("capabilities", [])
	if not capabilities is Array:
		return false
	var names: Array = capabilities
	return names.has(method)


func _send(method: String, params: Dictionary, timeout: int) -> int:
	var id: int = _next_id
	var line: String = JSON.stringify({"id": id, "method": method, "params": params})
	if line.to_utf8_buffer().size() > ServiceProtocol.MAX_LINE_BYTES:
		error_message = "request %s is larger than the line limit" % method
		error_code = ServiceProtocol.ERR_REQUEST_TOO_LARGE
		return -1
	_next_id += 1
	_pending[id] = {"method": method, "deadline": _now() + timeout, "timeout": timeout}
	if not _transport.send_line(line):
		var reason: String = _transport.last_error()
		_fail(ServiceProtocol.ERR_TRANSPORT_CLOSED, reason if not reason.is_empty() else "write failed")
		return -1
	return id


func _handle_line(line: String) -> void:
	if line.strip_edges().is_empty():
		return
	if line.to_utf8_buffer().size() > ServiceProtocol.MAX_LINE_BYTES:
		_fail(ServiceProtocol.ERR_MALFORMED_LINE, "the service sent a line larger than the line limit")
		return
	var parsed: Variant = ServiceProtocol.parse_line(line)
	if not parsed is Dictionary:
		_fail(ServiceProtocol.ERR_MALFORMED_LINE, "the service sent a line that is not a JSON object: %s" % line.left(120))
		return
	var message: Dictionary = parsed
	if message.has("event"):
		_handle_event(message)
	elif message.has("id") and (message.has("result") or message.has("error")):
		_handle_response(message)
	else:
		_fail(ServiceProtocol.ERR_MALFORMED_LINE, "the service sent an object that is neither a response nor an event")


func _handle_event(message: Dictionary) -> void:
	var id: int = _as_id(message.get("id"))
	var data_value: Variant = message.get("data", {})
	var data: Dictionary = data_value if data_value is Dictionary else {}
	if _pending.has(id):
		var entry: Dictionary = _pending[id]
		var timeout: int = entry["timeout"]
		entry["deadline"] = _now() + timeout
	event_received.emit(id, str(message["event"]), data)


func _handle_response(message: Dictionary) -> void:
	var id: int = _as_id(message["id"])
	var error_value: Variant = message.get("error")
	if message["id"] == null and error_value is Dictionary:
		var report: Dictionary = error_value
		service_reported.emit(str(report.get("code", "")), str(report.get("message", "")))
		return
	if not _pending.has(id):
		unmatched_count += 1
		return
	var entry: Dictionary = _pending[id]
	_pending.erase(id)
	var method: String = str(entry["method"])
	var result_value: Variant = message.get("result")
	if error_value is Dictionary:
		var error: Dictionary = error_value
		var code: String = str(error.get("code", "EAWR-MODS-SVC-0000"))
		var text: String = str(error.get("message", ""))
		var data_value: Variant = error.get("data")
		if id == _hello_id and code == ServiceProtocol.SVC_PROTOCOL_NOT_SUPPORTED and data_value is Dictionary:
			# The service lists its own hello members in error.data so the launcher can explain.
			var service_hello: Dictionary = data_value
			var mismatch: String = _mismatch_message(_protocol_of(service_hello))
			if not mismatch.is_empty():
				hello_result = service_hello
				_become_incompatible(mismatch)
				return
		var data: Dictionary = data_value if data_value is Dictionary else {}
		request_failed.emit(id, method, code, text, data)
		if id == _hello_id:
			_fail(code, text)
	elif result_value is Dictionary:
		var result: Dictionary = result_value
		if id == _hello_id:
			_accept_hello(result)
		else:
			response_received.emit(id, method, result)
	else:
		_fail(ServiceProtocol.ERR_MALFORMED_LINE, "response %d has neither a result nor an error object" % id)


func _accept_hello(result: Dictionary) -> void:
	var version: Vector2i = _protocol_of(result)
	if version.x < 0:
		_fail(ServiceProtocol.ERR_MALFORMED_LINE, "the hello result has no protocol version")
		return
	hello_result = result
	var mismatch: String = _mismatch_message(version)
	if mismatch.is_empty():
		_set_state(State.READY)
	else:
		_become_incompatible(mismatch)


func _become_incompatible(message: String) -> void:
	error_code = ServiceProtocol.ERR_PROTOCOL_MISMATCH
	error_message = message
	_fail_pending(error_code, error_message)
	_close_transport()
	_set_state(State.INCOMPATIBLE)


func _expire(now: int) -> void:
	var overdue: Array[int] = []
	for id: int in _pending:
		var entry: Dictionary = _pending[id]
		var deadline: int = entry["deadline"]
		if int(str(entry["timeout"])) > 0 and deadline <= now:
			overdue.append(id)
	for id: int in overdue:
		var entry: Dictionary = _pending[id]
		_pending.erase(id)
		var method: String = str(entry["method"])
		var text: String = "the service did not answer %s in time" % method
		request_failed.emit(id, method, ServiceProtocol.ERR_TIMEOUT, text, {})
		if id == _hello_id:
			_fail(ServiceProtocol.ERR_TIMEOUT, text)
			return


func _fail(code: String, message: String) -> void:
	error_code = code
	error_message = message
	_fail_pending(code, message)
	_close_transport()
	_set_state(State.FAILED)


func _fail_pending(code: String, message: String) -> void:
	var open_requests: Dictionary = _pending
	_pending = {}
	for id: int in open_requests:
		var entry: Dictionary = open_requests[id]
		request_failed.emit(id, str(entry["method"]), code, message, {})


func _close_transport() -> void:
	if _transport != null:
		_transport.close()


func _set_state(new_state: State) -> void:
	if state == new_state:
		return
	state = new_state
	state_changed.emit(new_state)


func _now() -> int:
	if clock.is_valid():
		var now: int = clock.call()
		return now
	return Time.get_ticks_msec()


## Returns the service's protocol version as (major, minor), or (-1, -1) when it is missing.
static func _protocol_of(service_hello: Dictionary) -> Vector2i:
	var protocol_value: Variant = service_hello.get("protocol")
	if not protocol_value is Dictionary:
		return Vector2i(-1, -1)
	var protocol: Dictionary = protocol_value
	var major: int = _as_id(protocol.get("major"))
	var minor: int = _as_id(protocol.get("minor"))
	if major < 0 or minor < 0:
		return Vector2i(-1, -1)
	return Vector2i(major, minor)


## Returns "" when the service's version suits this launcher (or is unknown), else the player's message.
func _mismatch_message(version: Vector2i) -> String:
	if version.x < 0:
		return ""
	if version.x == ServiceProtocol.PROTOCOL_MAJOR and version.y >= minimum_minor:
		return ""
	var needs: String = "This launcher needs a newer EAWR."
	if version.x > ServiceProtocol.PROTOCOL_MAJOR:
		needs = "This EAWR needs a newer launcher."
	var template: String = "%s The EAWR mods service speaks eawr-mods-protocol %d.%d; "
	template += "this launcher needs %d.%d or a later %d.x."
	return template % [
		needs, version.x, version.y, ServiceProtocol.PROTOCOL_MAJOR, minimum_minor,
		ServiceProtocol.PROTOCOL_MAJOR]


## Ids and version numbers are integers; JSON numbers arrive as float. Anything else gives -1.
static func _as_id(value: Variant) -> int:
	if value is int:
		var whole: int = value
		return whole
	if value is float:
		var number: float = value
		if number == floorf(number) and number >= 0.0:
			return int(number)
	return -1

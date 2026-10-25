class_name PipeTransport
extends ServiceTransport
## Runs eawr_mods_service as a child process and talks to it over its stdin and stdout.
##
## This is the only file allowed to start processes (tools/lint.py enforces it). The service is a
## GUI-subsystem program and Godot starts piped children without a console, so no window appears.
## stderr is free-form log text; the last lines are kept for diagnostics.

const READ_CHUNK_BYTES: int = 65536
const STDERR_TAIL_LINES: int = 50
const EXIT_GRACE_MSEC: int = 1000

var _path: String
var _arguments: PackedStringArray
var _stdio: FileAccess = null
var _stderr: FileAccess = null
var _pid: int = -1
var _pending: PackedByteArray = PackedByteArray()
var _stderr_pending: PackedByteArray = PackedByteArray()
var _stderr_tail: PackedStringArray = PackedStringArray()
var _error: String = ""


func _init(path: String, arguments: PackedStringArray = PackedStringArray()) -> void:
	_path = path
	_arguments = arguments


func open() -> bool:
	if not FileAccess.file_exists(_path):
		_error = "service executable not found"
		return false
	var started: Dictionary = OS.execute_with_pipe(_path, _arguments, false)
	if started.is_empty():
		_error = "could not start the service process"
		return false
	_stdio = started.get("stdio", null)
	_stderr = started.get("stderr", null)
	var pid: int = started.get("pid", -1)
	_pid = pid
	if _stdio == null or _pid <= 0:
		_error = "the service process has no pipes"
		close()
		return false
	return true


func send_line(line: String) -> bool:
	if not is_open():
		return false
	_stdio.store_buffer((line + "\n").to_utf8_buffer())
	_stdio.flush()
	if _stdio.get_error() != OK:
		_error = "write to the service failed"
		return false
	return true


func read_lines() -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	if _stdio == null:
		return lines
	_pending.append_array(_drain(_stdio))
	lines = _take_lines(true)
	if _stderr != null:
		_stderr_pending.append_array(_drain(_stderr))
		_stderr_tail.append_array(_take_lines(false))
		while _stderr_tail.size() > STDERR_TAIL_LINES:
			_stderr_tail.remove_at(0)
	return lines


func is_open() -> bool:
	return _stdio != null and _pid > 0 and OS.is_process_running(_pid)


func close() -> void:
	if _stdio != null:
		_stdio.close()
		_stdio = null
	if _stderr != null:
		_stderr.close()
		_stderr = null
	if _pid > 0:
		# Closing stdin asks the service to exit; give it a moment before ending it.
		var waited: int = 0
		while OS.is_process_running(_pid) and waited < EXIT_GRACE_MSEC:
			OS.delay_msec(20)
			waited += 20
		if OS.is_process_running(_pid):
			OS.kill(_pid)
		_pid = -1


func last_error() -> String:
	return _error


func stderr_tail() -> PackedStringArray:
	return _stderr_tail


static func _drain(file: FileAccess) -> PackedByteArray:
	var received: PackedByteArray = PackedByteArray()
	while true:
		var chunk: PackedByteArray = file.get_buffer(READ_CHUNK_BYTES)
		received.append_array(chunk)
		if chunk.size() < READ_CHUNK_BYTES:
			break
	return received


## Removes complete lines from the stdout (or stderr) buffer and returns them. An unterminated run
## longer than the line limit is returned as one line so the client can reject it instead of
## buffering without bound.
func _take_lines(from_stdout: bool) -> PackedStringArray:
	var buffer: PackedByteArray = _pending if from_stdout else _stderr_pending
	var lines: PackedStringArray = PackedStringArray()
	var start: int = 0
	var newline: int = buffer.find(10, start)
	while newline >= 0:
		lines.append(buffer.slice(start, newline).get_string_from_utf8().trim_suffix("\r"))
		start = newline + 1
		newline = buffer.find(10, start)
	if buffer.size() - start > ServiceProtocol.MAX_LINE_BYTES:
		lines.append(buffer.slice(start).get_string_from_utf8())
		start = buffer.size()
	if from_stdout:
		_pending = buffer.slice(start)
	else:
		_stderr_pending = buffer.slice(start)
	return lines

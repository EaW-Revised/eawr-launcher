class_name ZipImportJob
extends RefCounted
## State shared between the thread that unpacks a zip and the screen that shows its progress and can cancel it.
## Every member is guarded by one mutex, so either side may call any method at any time.

var _mutex: Mutex = Mutex.new()
var _cancelled: bool = false
var _done: int = 0
var _total: int = 0
var _finished: bool = false
var _result: Dictionary = {}
## Test seam: cancel by itself once this many bytes are written (-1 = never), to cancel "half way" deterministically.
var cancel_after_bytes: int = -1


func cancel() -> void:
	_mutex.lock()
	_cancelled = true
	_mutex.unlock()


func is_cancelled() -> bool:
	_mutex.lock()
	var value: bool = _cancelled
	_mutex.unlock()
	return value


func set_total(bytes: int) -> void:
	_mutex.lock()
	_total = bytes
	_mutex.unlock()


func add_done(bytes: int) -> void:
	_mutex.lock()
	_done += bytes
	if cancel_after_bytes >= 0 and _done >= cancel_after_bytes:
		_cancelled = true
	_mutex.unlock()


## {"done": bytes written so far, "total": bytes to write}.
func progress() -> Dictionary:
	_mutex.lock()
	var value: Dictionary = {"done": _done, "total": _total}
	_mutex.unlock()
	return value


func finish(result: Dictionary) -> void:
	_mutex.lock()
	_result = result
	_finished = true
	_mutex.unlock()


func is_finished() -> bool:
	_mutex.lock()
	var value: bool = _finished
	_mutex.unlock()
	return value


func result() -> Dictionary:
	_mutex.lock()
	var value: Dictionary = _result
	_mutex.unlock()
	return value

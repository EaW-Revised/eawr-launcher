class_name RowCounts
extends RefCounted
## Added and removed lines of the files on screen in the file tree, counted one file at a time the way the compare
## window counts them; the text comparison runs on a worker thread. Results are kept until forget().

## A result is in.
signal counted()

var source: CopySource
## Tests switch the worker thread off.
var threaded: bool = true

## "layer|path" -> {plus, minus} or {text}
var _known: Dictionary = {}
var _queue: PackedStringArray = PackedStringArray()
var _profile: String = ""
var _layer: String = ""
var _busy: bool = false
var _turn: int = 0
var _task: int = -1


func _init(copies: CopySource) -> void:
	source = copies


func forget() -> void:
	_known.clear()
	_queue.clear()
	_busy = false
	_turn += 1


## {} until counted.
func of(layer: String, path: String) -> Dictionary:
	return ManagerState.object(_known.get(layer + "|" + path))


## Replaces what is waiting with `paths`, the rows on screen now.
func want(profile: String, layer: String, paths: PackedStringArray) -> void:
	if profile != _profile:
		forget()
		_profile = profile
	_layer = layer
	_queue = paths
	if not _busy:
		_next()


func pending() -> int:
	return _queue.size() + (1 if _busy else 0)


func _next() -> void:
	while not _queue.is_empty() and _known.has(_layer + "|" + _queue[0]):
		_queue.remove_at(0)
	if _busy or _queue.is_empty() or not source.available():
		return
	var path: String = _queue[0]
	_queue.remove_at(0)
	_busy = true
	var layer: String = _layer
	var turn: int = _turn
	source.list(_profile, path, func(value: Dictionary, code: String, _message: String) -> void:
		if turn != _turn:
			return
		if not code.is_empty():
			_done(turn, layer, path, {"text": ""})
			return
		var picked: Dictionary = CopyCompare.pick(ManagerState.rows(value.get("copies")), layer)
		var others: Array[Dictionary] = picked["others"]
		if others.is_empty():
			_done(turn, layer, path, {"text": ""})
			return
		var chosen: int = picked["chosen"]
		var used: Dictionary = picked["used"]
		_kind(turn, layer, path, others[chosen], used))


func _kind(turn: int, layer: String, path: String, other: Dictionary, used: Dictionary) -> void:
	var kind: String = CopyCompare.kind_of(path)
	if kind == "sound" or kind == "binary":
		_done(turn, layer, path, {"text": "binary"})
	elif maxi(int(str(other.get("size", 0))), int(str(used.get("size", 0)))) > IdenticalCheck.MOST_BYTES:
		_done(turn, layer, path, {"text": "too large"})
	elif kind.is_empty():
		source.read(_profile, str(used.get("copy_id", "")), func(bytes: PackedByteArray, code: String, _message: String) -> void:
			if turn != _turn:
				return
			if code.is_empty() and TextDecode.is_text(path, bytes):
				_fetch(turn, layer, path, [other, used], [], false)
			else:
				_done(turn, layer, path, {"text": "binary" if code.is_empty() else ""}), true)
	else:
		_fetch(turn, layer, path, [other, used], [], kind == "table")


## Reads the other copy, then the used one, then compares.
func _fetch(turn: int, layer: String, path: String, copies: Array, got: Array, table: bool) -> void:
	if got.size() == copies.size():
		_compare(turn, layer, path, got, table)
		return
	var copy: Dictionary = copies[got.size()]
	var done: Callable = func(value: Variant, code: String, _message: String) -> void:
		if turn != _turn:
			return
		if code == "EAWR-MODS-SVC-0018":
			_done(turn, layer, path, {"text": "binary"})
		elif code == ServiceProtocol.ERR_REQUEST_TOO_LARGE:
			_done(turn, layer, path, {"text": "too large"})
		elif not code.is_empty():
			_done(turn, layer, path, {"text": ""})
		else:
			got.append(value)
			_fetch(turn, layer, path, copies, got, table)
	if table:
		source.strings(_profile, str(copy.get("copy_id", "")), done)
	else:
		source.read(_profile, str(copy.get("copy_id", "")), done)


func _compare(turn: int, layer: String, path: String, got: Array, table: bool) -> void:
	var work: Callable = func() -> Dictionary:
		return _numbers(got[0], got[1], path, table)
	if not threaded:
		var now: Dictionary = work.call()
		_done(turn, layer, path, now)
		return
	_finish_task()
	_task = WorkerThreadPool.add_task(func() -> void:
		var result: Dictionary = work.call()
		_done.call_deferred(turn, layer, path, result))


static func _numbers(left: Variant, right: Variant, path: String, table: bool) -> Dictionary:
	if table:
		var a: Array = left
		var b: Array = right
		var keys: Dictionary = StringsDiff.compare(a, b)
		if int(str(keys["added"])) + int(str(keys["removed"])) + int(str(keys["changed"])) == 0:
			return {"text": "no differences"}
		return {"text": "+%s / -%s keys, %s changed" % [CountText.grouped(keys["added"]), CountText.grouped(keys["removed"]),
			CountText.grouped(keys["changed"])]}
	var a_bytes: PackedByteArray = left
	var b_bytes: PackedByteArray = right
	if TextDecode.has_nul(a_bytes) or TextDecode.has_nul(b_bytes):
		return {"text": "binary"}
	var result: Dictionary = FunctionalDiff.compare(TextDecode.decode(a_bytes), TextDecode.decode(b_bytes), path, false)
	if int(str(result["plus"])) + int(str(result["minus"])) == 0:
		return {"text": "identical" if a_bytes == b_bytes else "no differences"}
	return {"plus": result["plus"], "minus": result["minus"]}


func _done(turn: int, layer: String, path: String, result: Dictionary) -> void:
	if turn != _turn:
		return
	_finish_task()
	_busy = false
	_known[layer + "|" + path] = result
	counted.emit()
	# Not at once: a service that answers in the same call would nest one file inside the other.
	_next.call_deferred()


func _finish_task() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)

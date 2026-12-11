class_name IdenticalCheck
extends RefCounted
## For "Hide identical copies": the service only knows byte-identical copies, so text copies that differ are read
## and compared here, one pair at a time, and marked identical when only layout or comments differ.

## Marks were added, or the last pair is done.
signal changed()

const TEXT: PackedStringArray = ["lua", "xml", "txt", "rc", "ini", "cfg", "json", "csv"]
## Larger copies stay listed rather than being pulled into the launcher.
const MOST_BYTES: int = 1000000
const REPORT_EVERY: int = 50

## (profile, copy_id, done(bytes, code, message)), as CopySource.read.
var read: Callable
var _known: Dictionary = {}
var _queue: Array[Dictionary] = []
var _profile: String = ""
var _busy: bool = false
var _done: int = 0
var _marked: bool = false
var _turn: int = 0


func _init(reader: Callable) -> void:
	read = reader


func pending() -> int:
	return _queue.size() + (1 if _busy else 0)


## Drops what was learned: the file index was read again.
func forget() -> void:
	_known.clear()
	_queue.clear()
	_busy = false
	_turn += 1


## Marks what is already known and compares the rest; `entries` are ConflictSource entries, marked in place.
func want(profile: String, entries: Array[Dictionary]) -> void:
	if profile != _profile:
		forget()
		_profile = profile
	_queue.clear()
	var marked: bool = false
	for entry: Dictionary in entries:
		if entry.get("identical", false) == true or not comparable(entry):
			continue
		var known: Variant = _known.get(_key(entry))
		if known == null:
			_queue.append(entry)
		elif known == true:
			entry["identical"] = true
			marked = true
	_queue.reverse() # taken from the back
	if marked:
		changed.emit()
	if not _busy:
		_next()


static func comparable(entry: Dictionary) -> bool:
	return TEXT.has(str(entry.get("path", "")).get_extension().to_lower()) \
		and not str(entry.get("copy_id", "")).is_empty() and not str(entry.get("other_copy_id", "")).is_empty() \
		and int(str(entry.get("size", 0))) <= MOST_BYTES and int(str(entry.get("other_size", 0))) <= MOST_BYTES


static func _key(entry: Dictionary) -> String:
	return "%s|%s" % [entry.get("copy_id", ""), entry.get("other_copy_id", "")]


func _next() -> void:
	if _queue.is_empty():
		return
	var entry: Dictionary = _queue.pop_back()
	var turn: int = _turn
	_busy = true
	read.call(_profile, str(entry["copy_id"]), func(left: PackedByteArray, code: String, _message: String) -> void:
		if turn != _turn:
			return
		if not code.is_empty():
			_stop()
			return
		read.call(_profile, str(entry["other_copy_id"]), func(right: PackedByteArray, other_code: String, _other: String) -> void:
			if turn != _turn:
				return
			if not other_code.is_empty():
				_stop()
				return
			_compared(entry, FunctionalDiff.same(left, right, str(entry.get("path", ""))))))


func _compared(entry: Dictionary, same: bool) -> void:
	_busy = false
	_known[_key(entry)] = same
	if same:
		entry["identical"] = true
		_marked = true
	_done += 1
	if _marked and (_queue.is_empty() or _done % REPORT_EVERY == 0):
		_marked = false
		changed.emit()
	elif _queue.is_empty():
		changed.emit()
	_next()


## The service stopped answering: what is left stays listed.
func _stop() -> void:
	_queue.clear()
	_busy = false
	changed.emit()

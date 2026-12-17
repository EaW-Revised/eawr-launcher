class_name DiffWindow
extends Window
## Double-click on a file (game#10301): the copy the game uses beside another copy of the same path, read-only.
## Text compares by what matters to the game, .dat tables by key, anything else by size and identity.

signal patch_wanted(copy: Dictionary)
signal play_wanted(copy: Dictionary)

const KEY: String = "window:diff"
const SOUNDS: PackedStringArray = ExternalOpen.SOUND_TYPES
const BINARIES: PackedStringArray = ["dds", "tga", "png", "jpg", "jpeg", "bmp", "alo", "ala", "bik", "ttf", "exe", "dll", "meg", "fx", "fxo"]
const TEXT_NOTE: String = "Only functional changes: formatting, blank lines and comments do not count."
const TABLE_NOTE: String = "A text database, shown as sorted key = text lines (read-only). Edit as patch copies the .dat as it is: you need your own .dat tool to edit it."
const SOUND_NOTE: String = "A sound: your system's player opens a temporary copy."
const MAX_TABLE_ROWS: int = 20000
## Room kept free around the window inside the window that holds it.
const MARGIN: int = 24
const MIN_SIZE: Vector2i = Vector2i(720, 420)

var model: ManagerModel
var source: CopySource
## Large files compare on a worker thread; tests switch it off.
var threaded: bool = true

var path: String = ""
var used: Dictionary = {}
var others: Array[Dictionary] = []
var opened: Dictionary = {}

var _profile: String = ""
var _kind: String = ""
var _generation: int = 0
var _bytes: Dictionary = {}
var _table_rows: Array = []
var _table_note: String = ""
var _changes: PackedInt32Array = PackedInt32Array()
var _change: int = -1
var _task: int = -1

var _ui: DiffLayout = DiffLayout.new()


func setup(state: ManagerModel, copies: CopySource) -> void:
	model = state
	source = copies
	visible = false
	min_size = MIN_SIZE
	wrap_controls = false
	close_requested.connect(close_window)
	window_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed("ui_cancel"):
			close_window())
	size_changed.connect(func() -> void:
		# Only the main window's size is worth remembering: a pop-out may be much smaller.
		if visible and get_parent() != null and get_parent().get_viewport() == get_tree().root:
			WindowMemory.save(self, model.names, KEY))
	add_child(_ui)
	_ui.other.item_selected.connect(func(_index: int) -> void:
		_generation += 1
		_show())
	_ui.previous.pressed.connect(func() -> void: step(-1))
	_ui.next.pressed.connect(func() -> void: step(1))
	_ui.comments.toggled.connect(func(_on: bool) -> void:
		if _kind == "text":
			_compare())
	_ui.filter.text_changed.connect(func(_text: String) -> void: _show_table())
	_ui.play_used.pressed.connect(func() -> void: play_wanted.emit(used))
	_ui.play_other.pressed.connect(func() -> void: play_wanted.emit(selected_other()))
	_ui.patch.pressed.connect(func() -> void: patch_wanted.emit(opened))
	_ui.close.pressed.connect(close_window)


## Shows `file` as seen from load order row `from_row` (the mod whose list it was opened from).
func open_file(file: String, from_row: String) -> void:
	_generation += 1
	path = file
	_profile = str(model.selected.get("id", ""))
	_bytes = {}
	_table_rows = []
	used = {}
	others = []
	opened = {}
	title = "Compare: " + file.get_file()
	_ui.title.full_text = file
	_ui.done.text = ""
	_blank("Reading...")
	if not visible:
		WindowMemory.restore(self, model.names, KEY, Vector2i(1180, 720))
		if model.names.ui_value(KEY) == null and get_parent() != null:
			move_to_center()
		if get_parent() != null:
			fit(get_parent().get_viewport().get_visible_rect().size)
		show()
	grab_focus()
	var generation: int = _generation
	source.list(_profile, file, func(value: Dictionary, code: String, message: String) -> void:
		if generation != _generation:
			return
		if not code.is_empty():
			_blank(_problem(code, message))
			return
		_listed(ManagerState.rows(value.get("copies")), from_row))


## Keeps the window inside the window that holds it (the main window or a pop-out), so its buttons stay reachable.
func fit(area: Vector2) -> void:
	var room: Vector2i = Vector2i(maxi(int(area.x) - MARGIN, 200), maxi(int(area.y) - MARGIN, 200))
	min_size = Vector2i(mini(MIN_SIZE.x, room.x), mini(MIN_SIZE.y, room.y))
	size = Vector2i(mini(size.x, room.x), mini(size.y, room.y))
	var free: Vector2i = Vector2i(maxi(int(area.x) - size.x, 0), maxi(int(area.y) - size.y, 0))
	position = Vector2i(clampi(position.x, 0, free.x), clampi(position.y, 0, free.y))


func close_window() -> void:
	_generation += 1
	hide()


func report(text: String) -> void:
	_ui.done.text = text
	_ui.done.visible = not text.is_empty()


func step(by: int) -> void:
	if _changes.is_empty():
		return
	_change = posmod(_change + by, _changes.size()) if _change >= 0 else (0 if by > 0 else _changes.size() - 1)
	_ui.panes.jump(_changes[_change])


func selected_other() -> Dictionary:
	return others[_ui.other.selected] if _ui.other.selected >= 0 and _ui.other.selected < others.size() else {}


func _listed(copies: Array[Dictionary], from_row: String) -> void:
	for copy: Dictionary in copies:
		if str(copy.get("state", "")) == "used" and used.is_empty():
			used = copy
		else:
			others.append(copy)
		if str(copy.get("row", "")) == from_row and opened.is_empty():
			opened = copy
	if copies.is_empty():
		_blank("The game has no copy of this file any more. Run the load check again.")
		return
	if used.is_empty():
		used = opened if not opened.is_empty() else copies[0]
		others.erase(used)
	if opened.is_empty():
		opened = used
	_ui.other.clear()
	var chosen: int = 0
	for index: int in others.size():
		var copy: Dictionary = others[index]
		var state: String = "Never read: " if str(copy.get("state", "")) == "never_read" else "Overridden: "
		_ui.other.add_item(state + CopyNames.copy(model, copy))
		if copy == opened:
			chosen = index
	if opened == used:
		# The used copy's own mod is open: the next other mod's copy, not a second copy from the same one.
		for index: int in others.size():
			if str(others[index].get("row", "")) != str(used.get("row", "")):
				chosen = index
				break
	if not others.is_empty():
		_ui.other.select(chosen)
		_ui.other.refit()
	var never: bool = str(used.get("state", "")) != "used"
	_ui.used_name.full_text = ("Never read: " if never else "Used: ") + CopyNames.copy(model, used)
	_ui.patch.disabled = false
	_ui.patch.tooltip_text = "Copies %s's file into your patch mod." % CopyNames.copy(model, opened)
	var extension: String = path.get_extension().to_lower()
	if extension == "dat":
		_kind = "table"
	elif SOUNDS.has(extension):
		_kind = "sound"
	elif BINARIES.has(extension):
		_kind = "binary"
	elif TextDecode.TEXT_TYPES.has(extension):
		_kind = "text"
	else:
		_sniff()
		return
	_show()


## A name that says nothing: the content decides whether the file is text.
func _sniff() -> void:
	var generation: int = _generation
	source.read(_profile, str(used.get("copy_id", "")), func(bytes: PackedByteArray, code: String, _message: String) -> void:
		if generation != _generation:
			return
		_kind = "text" if code.is_empty() and TextDecode.is_text(path, bytes) else "binary"
		_show(), true)


func _show() -> void:
	var single: bool = others.is_empty()
	_ui.sides.visible = not single
	_ui.bar.visible = not single and (_kind == "text" or _kind == "table")
	_ui.comments.visible = _kind == "text"
	_ui.filter.visible = _kind == "table"
	_ui.play_used.visible = _kind == "sound"
	_ui.play_other.visible = _kind == "sound" and not single
	_ui.panes.visible = _kind == "text" or _kind == "table"
	_ui.filler.visible = not _ui.panes.visible
	var alone: String = ""
	if single:
		alone = "The game never reads this file: plain view." if str(used.get("state", "")) != "used" else "Only %s has this file: plain view." % CopyNames.copy(model, used)
	match _kind:
		"sound":
			_ui.note.text = (alone.trim_suffix(": plain view.") + "." if single else _identity()) + " " + SOUND_NOTE
		"binary":
			_ui.note.text = "Not a text file. " + (_size(used) + "." if single else _identity())
		"text":
			_ui.note.text = alone if single else TEXT_NOTE
			_load([used] if single else [selected_other(), used], false)
		"table":
			_table_note = (alone + " " if single else "") + TABLE_NOTE
			_ui.note.text = _table_note
			_load([used] if single else [selected_other(), used], true)


## "A: 12 bytes. B: 14 bytes. Different."
func _identity() -> String:
	var other: Dictionary = selected_other()
	var same: bool = other.get("sha256") != null and other.get("sha256") == used.get("sha256")
	return "%s. %s. %s" % [_size(other), _size(used), "Identical." if same else "Different."]


func _size(copy: Dictionary) -> String:
	return "%s: %s bytes" % [CopyNames.copy(model, copy), CountText.grouped(copy.get("size", 0))]


## Fetches what is not here yet, then compares.
func _load(copies: Array, table: bool) -> void:
	for copy: Dictionary in copies:
		var id: String = str(copy.get("copy_id", ""))
		if _bytes.has(id):
			continue
		_ui.count.text = "Reading..."
		var generation: int = _generation
		var done: Callable = func(value: Variant, code: String, message: String) -> void:
			if generation != _generation:
				return
			if code == "EAWR-MODS-SVC-0018":
				_kind = "binary"
				_show()
			elif not code.is_empty():
				_blank(_problem(code, message))
			else:
				_bytes[id] = value
				_show()
		if table:
			source.strings(_profile, id, done)
		else:
			source.read(_profile, id, done)
		return
	_compare()


func _compare() -> void:
	var needed: Array[Dictionary] = [used]
	if not others.is_empty():
		needed.append(selected_other())
	for copy: Dictionary in needed:
		# Still being read: the answer compares with the switches as they are then.
		if not _bytes.has(str(copy.get("copy_id", ""))):
			return
	if _kind == "text":
		for copy: Dictionary in needed:
			var bytes: PackedByteArray = _bytes[str(copy.get("copy_id", ""))]
			if TextDecode.has_nul(bytes):
				_kind = "binary"
				_show()
				return
	var first: Variant = _bytes[str((selected_other() if not others.is_empty() else used).get("copy_id", ""))]
	var second: Variant = _bytes[str(used.get("copy_id", ""))]
	_ui.count.text = "Comparing..."
	var single: bool = others.is_empty()
	var table: bool = _kind == "table"
	var comments: bool = _ui.comments.button_pressed
	var file: String = path
	var generation: int = _generation
	var work: Callable = func() -> Dictionary:
		if table:
			var a: Array = first
			var b: Array = second
			return StringsDiff.compare([] if single else a, b)
		var left_bytes: PackedByteArray = first
		var right_bytes: PackedByteArray = second
		var right: String = TextDecode.decode(right_bytes)
		if single:
			return {"right": right.split("\n")}
		var left: String = TextDecode.decode(left_bytes)
		var result: Dictionary = FunctionalDiff.compare(left, right, file, comments)
		result["left"] = left.split("\n")
		result["right"] = right.split("\n")
		result["identical"] = left_bytes == right_bytes
		return result
	if not threaded:
		var now: Dictionary = work.call()
		_present(generation, now)
		return
	_finish_task()
	_task = WorkerThreadPool.add_task(func() -> void:
		var result: Dictionary = work.call()
		_present.call_deferred(generation, result))


func _present(generation: int, result: Dictionary) -> void:
	if generation != _generation:
		return
	_finish_task()
	_change = -1
	if _kind == "table":
		_table_rows = result["rows"]
		_ui.count.text = "%s keys added, %s removed, %s changed" % [CountText.grouped(result["added"]), CountText.grouped(result["removed"]), CountText.grouped(result["changed"])]
		if others.is_empty():
			_ui.count.text = ""
		_show_table()
		return
	var right: PackedStringArray = result["right"]
	if others.is_empty():
		_changes = PackedInt32Array()
		_ui.panes.show_plain(right, path.get_extension())
		return
	var left: PackedStringArray = result["left"]
	var rows: Array = result["rows"]
	_ui.panes.show_diff(left, right, rows, path.get_extension())
	_changes = result["changes"]
	var plus: int = result["plus"]
	var minus: int = result["minus"]
	if plus + minus > 0:
		_ui.count.text = "[color=#8fd18f]+%s[/color] / [color=#e58b8b]-%s[/color]" % [_lines(plus), _lines(minus)]
	else:
		_ui.count.text = "The two copies are identical." if result["identical"] == true else "No functional differences"
	_ui.previous.disabled = _changes.is_empty()
	_ui.next.disabled = _changes.is_empty()


static func _lines(count: int) -> String:
	return "%s line%s" % [CountText.grouped(count), "" if count == 1 else "s"]


## The key rows, narrowed by the filter box; a very long list shows its first part.
func _show_table() -> void:
	var wanted: String = _ui.filter.text.strip_edges().to_lower()
	var rows: Array = []
	var matching: int = 0
	for row: Array in _table_rows:
		if not wanted.is_empty() and not ("%s\n%s\n%s" % [row[0], row[1], row[2]]).to_lower().contains(wanted):
			continue
		matching += 1
		if rows.size() < MAX_TABLE_ROWS:
			rows.append(row)
	_change = -1
	_changes = PackedInt32Array(range(rows.size())) if not others.is_empty() else PackedInt32Array()
	_ui.previous.disabled = _changes.is_empty()
	_ui.next.disabled = _changes.is_empty()
	if others.is_empty():
		var lines: PackedStringArray = PackedStringArray()
		for row: Array in rows:
			lines.append(StringsDiff.line(str(row[0]), row[2]))
		_ui.panes.show_plain(lines, "")
	else:
		_ui.panes.show_strings(rows)
	_ui.note.text = _table_note
	if matching > rows.size():
		_ui.note.text += " Showing the first %s of %s keys: filter to see the rest." % [CountText.grouped(rows.size()), CountText.grouped(matching)]


func _blank(text: String) -> void:
	_ui.note.text = text
	_ui.count.text = ""
	_changes = PackedInt32Array()
	for control: Control in [_ui.sides, _ui.bar, _ui.panes, _ui.play_used, _ui.play_other]:
		control.visible = false
	_ui.filler.visible = true
	_ui.patch.disabled = used.is_empty()


static func _problem(code: String, message: String) -> String:
	if code == "EAWR-MODS-SVC-0005":
		return "The file list is out of date. Run the load check again. (%s)" % message
	return "The file could not be read: %s" % message


func _finish_task() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_finish_task()

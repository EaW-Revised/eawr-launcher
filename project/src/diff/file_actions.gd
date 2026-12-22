class_name FileActions
extends Node
## What the conflict view can do with a file: compare its copies, play a sound, and "Edit as patch".
## The view calls these; the answers come back as one line of text to show where the player clicked.

## Edit as patch ended; `mod_layer` is {} when nothing was copied.
signal patch_done(message: String, mod_layer: Dictionary)
## What playing a sound did.
signal reported(message: String)

var model: ManagerModel
var source: CopySource
var opener: ExternalOpen = ExternalOpen.new()
var patch: PatchFlow = PatchFlow.new()
var window: DiffWindow = DiffWindow.new()
var patch_file: PatchFileFlow = PatchFileFlow.new()
var features: SubmodFeatures = SubmodFeatures.new()

var _from_window: bool = false


## `order_dirty`: () -> bool, true while the load order has unsaved edits.
func setup(state: ManagerModel, order_dirty: Callable) -> void:
	model = state
	source = CopySource.new(model.client)
	opener.clear()
	patch.setup(model, source, opener)
	patch.order_dirty = order_dirty
	patch.finished.connect(func(message: String, mod_layer: Dictionary) -> void:
		if _from_window:
			window.report(message)
		patch_done.emit(message, mod_layer))
	add_child(patch)
	window.setup(model, source)
	window.patch_wanted.connect(func(copy: Dictionary) -> void:
		_from_window = true
		patch.start([_entry(window.path, copy)]))
	window.play_wanted.connect(func(copy: Dictionary) -> void: _play_copy(window.path, copy, copy == window.used, true))
	add_child(window)
	patch_file.setup(model, source)
	patch_file.finished.connect(func(message: String) -> void: reported.emit(message))
	add_child(patch_file)
	features.setup(model, source)
	add_child(features)


## A window of these actions is open: they must not move to another window now.
func asking() -> bool:
	return window.visible or patch.question.visible or patch_file.preview.visible or features.visible


func available() -> bool:
	return source != null and source.available()


## Double-click or Enter on a file of load order row `row`. A sound also starts playing.
func open(path: String, row: String) -> void:
	window.open_file(path, row)
	if DiffWindow.SOUNDS.has(path.get_extension().to_lower()):
		_play(path, row, true, true)


## Play used copy / Play other copy (the copy of `row`, or the next one the game passes over).
func play(path: String, row: String, used: bool) -> void:
	_play(path, row, used, false)


## The Edit as patch button and right-click entry; `entries` are {path, copy_id, size}.
func edit_as_patch(entries: Array) -> void:
	_from_window = false
	patch.start(entries)


func _play(path: String, row: String, used: bool, from_window: bool) -> void:
	source.list(str(model.selected.get("id", "")), path, func(value: Dictionary, code: String, message: String) -> void:
		if not code.is_empty():
			reported.emit("The sound could not be read: %s" % message)
			return
		var chosen: Dictionary = {}
		for copy: Dictionary in ManagerState.rows(value.get("copies")):
			var is_used: bool = str(copy.get("state", "")) == "used"
			if used and is_used:
				chosen = copy
			elif not used and not is_used and (chosen.is_empty() or str(copy.get("row", "")) == row):
				chosen = copy
		if chosen.is_empty():
			reported.emit("There is no %s copy of this file." % ("used" if used else "other"))
			return
		_play_copy(path, chosen, used, from_window))


func _play_copy(path: String, copy: Dictionary, used: bool, from_window: bool) -> void:
	source.read(str(model.selected.get("id", "")), str(copy.get("copy_id", "")), func(bytes: PackedByteArray, code: String, message: String) -> void:
		var text: String = "Opened the %s copy in your system's player." % ("used" if used else "other")
		if not code.is_empty():
			text = "The sound could not be read: %s" % message
		else:
			var file: String = opener.temporary(path, AdpcmWav.playable(bytes))
			if file.is_empty() or not opener.play(file):
				text = "The sound could not be opened."
		if from_window:
			window.report(text)
		reported.emit(text))


static func _entry(path: String, copy: Dictionary) -> Dictionary:
	return {"path": path, "copy_id": copy.get("copy_id", ""), "size": copy.get("size", 0)}

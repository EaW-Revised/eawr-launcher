class_name PatchFlow
extends Node
## "Edit as patch" (game#10301): copy the chosen copies into the profile's patch mod (the service writes, only there),
## add that mod to the bottom of the load order and hand the copies to the player's program. Asks before a large copy
## and warns once about what a patch costs.

## `mod_layer` is {} when nothing was copied.
signal finished(message: String, mod_layer: Dictionary)

const OPEN_DIRECTLY: int = 5
const CONFIRM_FILES: int = 20
const CONFIRM_BYTES: int = 50000000
const MOST: int = 4000
const WARNED: String = "patch_warning_seen"
const WARNING: String = "The copy goes into your patch mod and is used instead of the original. It hides later updates of the original mod, and multiplayer will likely not match players without the same change. This is said once."

var model: ManagerModel
var source: CopySource
var opener: ExternalOpen
## () -> bool: the load order has edits that are not saved.
var order_dirty: Callable = func() -> bool: return false
var question: ConfirmationDialog = ConfirmationDialog.new()

var _yes: Callable = Callable()
var _profile: String = ""
var _ids: PackedStringArray = PackedStringArray()
var _tables: bool = false
var _busy: bool = false
var _saving_key: String = ""


func setup(state: ManagerModel, copies: CopySource, programs: ExternalOpen) -> void:
	model = state
	source = copies
	opener = programs
	question.ok_button_text = "Continue"
	question.dialog_autowrap = true
	question.min_size = Vector2i(520, 0)
	question.confirmed.connect(func() -> void:
		var next: Callable = _yes
		_yes = Callable()
		if next.is_valid():
			next.call())
	question.canceled.connect(func() -> void:
		_yes = Callable()
		_busy = false)
	add_child(question)


## `entries`: {path, copy_id, size} of the files to patch; a path named twice is taken once.
func start(entries: Array) -> void:
	if _busy or entries.is_empty():
		return
	if not _saving_key.is_empty():
		finished.emit("Still adding the last patch to the load order. Try again in a moment.", {})
		return
	if order_dirty.call() == true:
		finished.emit("Save or revert the load order first.", {})
		return
	if model.selected_is_builtin():
		finished.emit("Unmodded FoC has no mods. Use Profile, New copy… to make a profile you can add mods to.", {})
		return
	var seen: Dictionary = {}
	_ids = PackedStringArray()
	_tables = false
	for entry: Dictionary in entries:
		var path: String = str(entry.get("path", "")).to_lower()
		if seen.has(path) or str(entry.get("copy_id", "")).is_empty():
			continue
		seen[path] = true
		_ids.append(str(entry["copy_id"]))
		_tables = _tables or path.get_extension() == "dat"
	if _ids.is_empty():
		return
	if _ids.size() > MOST:
		finished.emit("Choose at most %s files at a time." % CountText.grouped(MOST), {})
		return
	_profile = str(model.selected.get("id", ""))
	_busy = true
	source.patch(_profile, _ids, true, _sized)


func _sized(result: Dictionary, code: String, message: String) -> void:
	if not code.is_empty():
		_refused(code, message)
		return
	var files: int = int(str(result.get("files", 0)))
	var bytes: int = int(str(result.get("bytes", 0)))
	if files > CONFIRM_FILES or bytes > CONFIRM_BYTES:
		_ask("Copy this many files?", "%s files, %s, will be copied into your patch mod." % [CountText.grouped(files), size_text(bytes)], _warn)
	else:
		_warn()


func _warn() -> void:
	if model.names.setting(WARNED) == true:
		_copy()
		return
	_ask("Edit as patch", WARNING, func() -> void:
		model.names.set_setting(WARNED, true)
		_copy())


func _copy() -> void:
	source.patch(_profile, _ids, false, _copied)


func _copied(result: Dictionary, code: String, message: String) -> void:
	_busy = false
	if code == ServiceProtocol.ERR_TRANSPORT_CLOSED:
		finished.emit("The copy may be incomplete: the mods service stopped. Look in your patch mod before using it.", {})
		return
	if not code.is_empty():
		_refused(code, message)
		return
	var written: int = int(str(result.get("files", 0)))
	var kept: int = int(str(result.get("already_there", 0)))
	var extracted: int = int(str(result.get("from_archive", 0)))
	var total: int = written + kept
	var folder: String = str(result.get("folder", ""))
	var text: String = "%s file%s in %s" % [CountText.grouped(total), "" if total == 1 else "s", folder]
	if extracted > 0:
		text += ", %s taken out of a .meg" % CountText.grouped(extracted)
	if kept > 0:
		text += ", %s already there and left as they were" % CountText.grouped(kept)
	text += ". " + _open(result, total, folder)
	if _tables:
		text += " A .dat is copied as it is: you need your own .dat tool to edit it."
	var layer: Dictionary = ManagerState.object(result.get("mod_layer"))
	var same_profile: bool = model.selected.get("id") == _profile
	if not same_profile:
		text += " You switched profiles meanwhile, so the patch mod was not added to that load order: add it there yourself."
	finished.emit(text, layer)
	if same_profile:
		_add_to_order(layer)


## Up to five files open one by one; more, or any file that may not be opened by itself, open the patch folder.
func _open(result: Dictionary, total: int, folder: String) -> String:
	var paths: Array = result.get("paths", []) if result.get("paths") is Array else []
	var direct: bool = total <= OPEN_DIRECTLY and not paths.is_empty()
	for path: Variant in paths:
		direct = direct and ExternalOpen.editable(str(path), model.names)
	var program: String = "the text editor" if ExternalOpen.program(model.names).is_empty() else "your program"
	if direct:
		var failed: int = 0
		for path: Variant in paths:
			if not opener.edit(str(path), model.names):
				failed += 1
		if failed == 0:
			return "Opened in %s." % program
	var shown: String = "Opened the patch folder." if opener.open_folder(folder) else "The patch folder could not be opened."
	return "Could not open them in %s (see Preferences). %s" % [program, shown] if direct else shown


## The patch mod belongs at the bottom of the shown order (stored first, the strongest). No load check starts by itself:
## the player runs it by hand, and the file view says when the index is out of date.
func _add_to_order(mod_layer: Dictionary) -> void:
	var key: String = str(mod_layer.get("key", ""))
	if key.is_empty():
		return
	if _in_order(key):
		return
	var lists: ManagerListState = model.profile_lists.state
	var draft: Dictionary = lists.read(model.selected)
	var layers: Array[Dictionary] = ManagerState.rows(draft.get("layers"))
	var found: bool = false
	for layer: Dictionary in layers:
		if str(layer.get("key", "")) == key:
			layer["enabled"] = true
			found = true
	if not found:
		layers.push_front({"key": key, "root": str(mod_layer.get("root", "")), "enabled": true})
		for separator: Dictionary in ManagerState.rows(draft.get("separators")):
			separator["before"] = int(str(separator.get("before", 0))) + 1
	draft["layers"] = layers
	if lists.write(draft, ManagerListState.active_layers(draft)) != OK:
		_not_added()
		return
	var profile: Dictionary = model.selected.duplicate(true)
	profile["layers"] = ManagerListState.active_layers(draft)
	profile["order_source"] = "player"
	profile["separators"] = []
	_saving_key = key
	model.save_order(profile)
	model.changed.connect(_order_saved)
	_order_saved()


func _order_saved() -> void:
	if model.busy or _saving_key.is_empty():
		return
	model.changed.disconnect(_order_saved)
	var key: String = _saving_key
	_saving_key = ""
	if not _in_order(key):
		_not_added()


func _in_order(key: String) -> bool:
	for layer: Dictionary in ManagerState.rows(model.selected.get("layers")):
		if str(layer.get("key", "")) == key:
			return true
	return false


func _not_added() -> void:
	model.show_error("The files were copied, but the patch mod could not be added to the load order. Add it at the bottom of the mods.")


func _ask(title: String, text: String, next: Callable) -> void:
	_yes = next
	question.title = title
	question.dialog_text = text
	question.popup_centered()
	DialogCentre.keep_centred(question)


func _refused(code: String, message: String) -> void:
	_busy = false
	var text: String = "Nothing was copied: %s" % message
	if code == ServiceProtocol.SVC_PROFILE_LOCKED:
		text = "Nothing was copied: a running game uses this profile. Close it first."
	elif code == "EAWR-MODS-SVC-0017":
		text = "Nothing was copied: the game folder cannot be written to."
	elif code == "EAWR-MODS-SVC-0005":
		text = "Nothing was copied: the file list is out of date. Run the load check again."
	finished.emit(text, {})


static func size_text(bytes: int) -> String:
	if bytes >= 1000000:
		return "%.1f MB" % (bytes / 1000000.0)
	return "%d KB" % maxi(1, roundi(bytes / 1000.0))

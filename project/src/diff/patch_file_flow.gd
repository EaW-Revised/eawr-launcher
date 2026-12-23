class_name PatchFileFlow
extends Node
## "Save as patch file" (mods service 1.20): turns the full copy of a file in the player's own mod into a small patch file
## with only its changes. The service writes the text and proves it; the player sees it first and gives it a name. The
## full copy is moved aside by the service, never deleted.

signal finished(message: String)

const NAME_MOST: int = 60
const WHOLE_FILES: Array[String] = ["dat", "meg", "dds", "tga", "png", "alo", "ala", "ted", "wav", "mp3", "bik", "fx", "fxo"]

var model: ManagerModel
var source: CopySource
var preview: ConfirmationDialog = ConfirmationDialog.new()
var patch_name: LineEdit = LineEdit.new()
var text: TextEdit = TextEdit.new()

var _about: Label = Label.new()
var _profile: String = ""
var _layer: String = ""
var _path: String = ""
var _busy: bool = false


func setup(state: ManagerModel, copies: CopySource) -> void:
	model = state
	source = copies
	preview.title = "Save as patch file"
	preview.ok_button_text = "Save patch file"
	preview.min_size = Vector2i(640, 460)
	var box: VBoxContainer = VBoxContainer.new()
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_about.custom_minimum_size.x = 600
	box.add_child(_about)
	var line: HBoxContainer = HBoxContainer.new()
	var label: Label = Label.new()
	label.text = "Name"
	line.add_child(label)
	patch_name.max_length = NAME_MOST
	patch_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	patch_name.tooltip_text = "Small letters, digits, - and _. Players see this name when the patch does not fit an updated mod."
	line.add_child(patch_name)
	box.add_child(line)
	text.editable = false
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(text)
	preview.add_child(box)
	patch_name.text_changed.connect(func(value: String) -> void: preview.get_ok_button().disabled = not good_name(value))
	preview.confirmed.connect(_save)
	add_child(preview)


func available() -> bool:
	return source != null and source.has_patch_files()


## Whether one chosen file of load order row `layer` can become a patch file: text, in a mod of the game's
## Mods folder, that is not a patch file's work already.
func fits(files: Array[Dictionary], layer: String) -> bool:
	return available() and files.size() == 1 and layer.begins_with("mods:") and files[0].get("patched", false) != true \
		and not WHOLE_FILES.has(str(files[0].get("path", "")).get_extension().to_lower())


func start(path: String, layer: String) -> void:
	if _busy or preview.visible:
		return
	_busy = true
	_profile = str(model.selected.get("id", ""))
	_layer = layer
	_path = path
	finished.emit("Comparing your copy with the file below it...")
	source.draft_patch(_profile, _layer, _path, _drafted)


func _drafted(result: Dictionary, code: String, message: String) -> void:
	_busy = false
	if not code.is_empty():
		finished.emit(_reason("No patch file was made", code, message))
		return
	if result.get("problem") != null:
		finished.emit("No patch file was made: %s." % str(result.get("problem")).trim_suffix("."))
		return
	var changes: int = int(str(result.get("changes", 0)))
	_about.text = "%s: %s change%s. The patch file takes the place of your full copy, so later updates of the original mod stay visible. Your copy is kept in the mod's \"Edited copies\" folder." % [
		_path.get_file(), CountText.grouped(changes), "" if changes == 1 else "s"]
	for note: Variant in CopySource.list_of(result.get("notes")):
		_about.text += "\nNote: %s." % str(note)
	text.text = str(result.get("text", ""))
	patch_name.text = suggested(_path)
	preview.get_ok_button().disabled = not good_name(patch_name.text)
	finished.emit("")
	preview.popup_centered()
	DialogCentre.keep_centred(preview)


func _save() -> void:
	if not good_name(patch_name.text):
		return
	_busy = true
	source.save_patch(_profile, _layer, _path, patch_name.text, text.text, _saved)


func _saved(result: Dictionary, code: String, message: String) -> void:
	_busy = false
	if code == ServiceProtocol.ERR_TRANSPORT_CLOSED:
		finished.emit("The mods service stopped while saving. Look in your mod's Patches folder before using it.")
	elif not code.is_empty():
		finished.emit(_reason("Nothing was saved", code, message))
	else:
		finished.emit("Saved as %s in the mod's Data/EAWR/Patches folder. Your full copy is now in its \"Edited copies\" folder. Run the load check to see the result." % str(result.get("file", "")).replace("\\", "/").get_file())


static func _reason(what: String, code: String, message: String) -> String:
	if code == ServiceProtocol.SVC_PROFILE_LOCKED:
		return what + ": a running game uses this profile. Close it first."
	if code == ServiceProtocol.SVC_BUSY:
		return what + ": the mods service is still reading records. Try again in a moment."
	if code == "EAWR-MODS-SVC-0017":
		return what + ": the mod folder cannot be written to."
	return "%s: %s." % [what, message.trim_suffix(".")]


static func good_name(value: String) -> bool:
	if value.is_empty() or value.length() > NAME_MOST:
		return false
	for letter: String in value:
		if not "abcdefghijklmnopqrstuvwxyz0123456789-_".contains(letter):
			return false
	return true


## The file's own name in the letters a patch name may have.
static func suggested(path: String) -> String:
	var made: String = ""
	for letter: String in path.get_file().get_basename().to_lower():
		made += letter if good_name(letter) else "-"
	return made.left(NAME_MOST)

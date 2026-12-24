class_name CopyNames
extends RefCounted
## How a copy is named to the player: the folder that ships it, and the .meg it is packed in.

const ROWS: Dictionary = {"builtin:revised": "Revised", "expansion": "Forces of Corruption", "base": "Empire at War",
	"slot:patch.meg": "Patch.meg", "slot:patch2.meg": "Patch2.meg", "slot:64patch.meg": "64Patch.meg"}


static func row(model: ManagerModel, key: String) -> String:
	if ROWS.has(key):
		return str(ROWS[key])
	return model.label_for_key(key)


static func copy(model: ManagerModel, entry: Dictionary) -> String:
	var layer: Variant = entry.get("layer")
	var text: String = row(model, str(layer if layer is String else entry.get("row", "")))
	if entry.get("patched_by") is Array: # the file as the submod's patches make it (1.21)
		return text + " (patched file)"
	var archive: Variant = entry.get("archive")
	return "%s (inside %s)" % [text, str(archive)] if archive is String else text

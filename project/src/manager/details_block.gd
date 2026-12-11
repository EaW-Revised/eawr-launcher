class_name DetailsBlock
extends RefCounted
## The aligned "Label:  value" lines under the description in the Details tab (Source, Folder).
## Presentation only: every value comes from the service row.

## Label column width in characters (v7: "Source:    Workshop ...").
const LABEL_WIDTH: int = 11
## Path parts kept in the short folder form; the rest becomes "...".
const FOLDER_PARTS: int = 4


static func line(label: String, value: String) -> String:
	# Always one space after the colon, also for labels as long as the column.
	return (label + ":").rpad(LABEL_WIDTH - 1) + " " + value


## v7's source wording for a layer key and its service row.
static func source(key: String, info: Dictionary) -> String:
	if key.begins_with("workshop:"):
		return "Workshop " + key.trim_prefix("workshop:")
	if key.begins_with("builtin:"):
		return "Built in"
	match str(info.get("kind", "")):
		"mods-folder": return "Mods folder"
		"manual": return "Manual"
		"base": return "Base game"
	return "Mods folder" if key.begins_with("mods:") else "Local"


## The last FOLDER_PARTS parts of a folder, "..." in front when cut; separators kept as given.
static func short_folder(root: String) -> String:
	var separator: String = "\\" if root.contains("\\") else "/"
	var parts: PackedStringArray = root.replace("/", separator).split(separator, false)
	if parts.size() <= FOLDER_PARTS:
		return root
	return "..." + separator + separator.join(parts.slice(parts.size() - FOLDER_PARTS))

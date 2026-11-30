class_name DetailsBlock
extends RefCounted
## The Details body as the v7 mock-up draws it: a fixed-width block of aligned "Label:  value" lines with no
## blank gaps (Source / Folder / Priority / Files / Overrides / Picture), then the modinfo facts and the summary.
## Presentation only: every value comes from the service row, the file totals and the icon store.

## Label column width in characters (v7: "Source:    Workshop ...").
const LABEL_WIDTH: int = 11
## Path parts kept in the short folder form; the rest becomes "...".
const FOLDER_PARTS: int = 4


static func line(label: String, value: String) -> String:
	# Always one space after the colon, also for labels as long as the column ("Load check:").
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


## "Files / Overrides / Overridden" from the load check's per-layer totals; a hint when there are none yet.
static func files(totals: Dictionary) -> String:
	if totals.is_empty():
		return line("Files", "run the load check to count them")
	return line("Files", "%-4d %s" % [int(str(totals.get("files", 0))), line("Overrides", "%-3d Overridden: %d" % [
		int(str(totals.get("wins", 0))), int(str(totals.get("loses", 0)))])])


## Where the picture came from, or the initials tile it falls back to.
static func picture(origin: String, size: Vector2i, initials: String) -> String:
	if origin.is_empty():
		return line("Picture", "none found (initials tile %s)" % initials)
	return line("Picture", origin + (" (%sx%s, shown scaled)" % [size.x, size.y] if size != Vector2i.ZERO else ""))


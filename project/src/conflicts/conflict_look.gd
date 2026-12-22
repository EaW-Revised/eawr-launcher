class_name ConflictLook
extends RefCounted
## How the file view words and colours its sections.

const TITLES: Dictionary = {"wins": "Wins over", "loses": "Loses to", "dead": "Never read", "only": "No conflicts"}
const SIGNS: Dictionary = {"wins": "+", "loses": "-", "dead": "-", "only": ""}
const TONES: Dictionary = {"wins": Color("8fe3b0"), "loses": Color("ffaaaa"), "dead": Color("ffaaaa"), "only": Color("e0e0e0")}


static func tone(section: String) -> Color:
	var color: Color = TONES[section]
	return color


## "Edit as patch" for this many chosen files.
static func patch_button(button: Button, count: int) -> void:
	button.disabled = count == 0
	button.text = "Edit as patch (%s files)" % CountText.grouped(count) if count > 1 else "Edit as patch"


## "+1,234" (or "1,234" for a section without a sign); "0" when empty.
static func count_text(section: String, count: int) -> String:
	return (str(SIGNS[section]) if count > 0 else "") + CountText.grouped(count)


static func files_text(count: int) -> String:
	return " file" if count == 1 else " files"


## Which of the two copies the game loads, for a file row's tooltip.
static func who_text(section: String, other: String) -> String:
	if other.is_empty():
		return ""
	if section == "wins":
		return "The game loads this mod's copy. Next copy it beats: %s." % other
	if section == "loses":
		return "The game loads %s's copy, not this one." % other
	return other


## A section that only looks empty says why: not loaded yet, not loadable, or all of it hidden as identical.
static func say_empty(section_row: TreeItem, state: String, hidden: int) -> void:
	if not state.is_empty():
		var said: String = "Loading..." if state == "loading" else "Could not be loaded"
		section_row.set_text(1, "")
		section_row.set_text(2, said)
		tooltips(section_row, said + ("" if state == "loading" else ": use \"Try again\" below."))
	elif hidden > 0:
		var text: String = "%s identical %s hidden" % [CountText.grouped(hidden), "copy" if hidden == 1 else "copies"]
		section_row.set_text(2, text)
		tooltips(section_row, text + ": untick \"Hide identical copies\" to see them.")


static func tooltips(row: TreeItem, text: String) -> void:
	for column: int in row.get_tree().columns:
		row.set_tooltip_text(column, text)


static func is_sound(path: String) -> bool:
	return path.get_extension().to_lower() in ["wav", "mp3"]


## A name cut in the middle to the room column 0 has at this depth of the tree.
static func fitted(text: String, row: TreeItem, width: float, wide: bool) -> String:
	var depth: int = 0
	var parent: TreeItem = row.get_parent()
	while parent != null:
		depth += 1
		parent = parent.get_parent()
	var room: float = maxf(width, 520.0) * (0.42 if wide else 0.56) - depth * 22.0
	return ConflictTree.middle(text, maxi(14, int(room / 8.0)))


## Cuts the names under `parent` again (their full text is in column 1's metadata).
static func refit(parent: TreeItem, width: float, wide: bool) -> void:
	if parent == null:
		return
	for child: TreeItem in parent.get_children():
		var full: Variant = child.get_metadata(1)
		if full is String:
			var name: String = full
			child.set_text(0, fitted(name, child, width, wide))
		refit(child, width, wide)

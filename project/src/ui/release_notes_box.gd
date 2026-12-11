class_name ReleaseNotesBox
extends VBoxContainer
## The release notes in Preferences: only the newest version's part (at most PREVIEW_LINES lines) with a `Show all` link
## that shows the whole text. Setting `text` resets it to the short form.

const PREVIEW_LINES: int = 8

var text: String = "":
	set = set_full_text
var _label: Label = Label.new()
var _more: LinkButton = LinkButton.new()


func _init() -> void:
	name = "ReleaseNotes"
	_label.name = "NotesText"
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_label)
	_more.name = "ShowAll"
	_more.text = "Show all"
	_more.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_more.pressed.connect(show_all)
	add_child(_more)
	set_full_text("")


func set_full_text(value: String) -> void:
	text = value
	_label.text = newest(value)
	_more.visible = _label.text != value
	visible = not value.is_empty()


func show_all() -> void:
	_label.text = text
	_more.visible = false


func shown_text() -> String:
	return _label.text


## The newest version's part of `notes`: from the start up to the next heading, after the first version heading
## (one that names a version such as 0.3.11), of that heading's level or higher (the notes of the version before),
## and at most PREVIEW_LINES lines. A title above the versions (`# Release notes`, then `## 0.3.11`) does not count;
## notes without a version heading cut at the second heading of the first heading's level.
static func newest(notes: String) -> String:
	var lines: PackedStringArray = notes.split("\n")
	var anchor: int = -1
	for index: int in lines.size():
		if _heading_marks(lines[index]).is_empty():
			continue
		if _names_version(lines[index]):
			anchor = index
			break
		if anchor < 0:
			anchor = index
	var depth: int = _heading_marks(lines[anchor]).length() if anchor >= 0 else 0
	var kept: PackedStringArray = PackedStringArray()
	for index: int in lines.size():
		var marks: String = _heading_marks(lines[index])
		if anchor >= 0 and index > anchor and not marks.is_empty() and marks.length() <= depth:
			break
		if kept.size() >= PREVIEW_LINES:
			break
		kept.append(lines[index])
	return "\n".join(kept).strip_edges() if kept.size() < lines.size() else notes


static func _names_version(line: String) -> bool:
	return RegEx.create_from_string("[0-9]+[.][0-9]+").search(line) != null


static func _heading_marks(line: String) -> String:
	var stripped: String = line.strip_edges(true, false)
	var count: int = 0
	while count < stripped.length() and stripped[count] == "#":
		count += 1
	return "#".repeat(count) if count > 0 and count < stripped.length() and stripped[count] == " " else ""

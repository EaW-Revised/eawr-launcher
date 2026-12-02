class_name ModinfoView
extends RefCounted
## What a mod's eaw.modinfo says, as the launcher shows it. The mods service sends the whole file
## under `metadata.modinfo` of each record (game src/mods/record.cpp, chain.cpp). Every reader here
## returns "" when the field is absent or has the wrong type: absent modinfo shows nothing.

const SUMMARY_LIMIT: int = 600

## Steam BBCode tags that carry no text of their own. Tags that wrap content keep the content.
static var _tag: RegEx = _compile(r"\[/?(?:b|i|u|s|strike|h[1-6]|url|list|olist|quote|code|noparse|spoiler|hr|table|tr|th|td|img|previewyoutube|color|size|center|left|right|p)(?:=[^\]]*)?\]")
static var _image: RegEx = _compile(r"(?s)\[img(?:=[^\]]*)?\].*?\[/img\]")
static var _item: RegEx = _compile(r"\[\*\]")


static func _compile(pattern: String) -> RegEx:
	var regex: RegEx = RegEx.new()
	regex.compile("(?i)" + pattern)
	return regex


## The modinfo object of one service record; {} when there is none.
static func of(info: Dictionary) -> Dictionary:
	return ManagerState.object(ManagerState.object(info.get("metadata")).get("modinfo"))


static func _text(info: Dictionary, field: String) -> String:
	var value: Variant = of(info).get(field)
	return str(value).strip_edges() if value is String or value is int or value is float else ""


## The version text as the modinfo file has it.
static func version(info: Dictionary) -> String:
	return _text(info, "version")

## The `icon` path exactly as written; ModIconFiles decides whether it is safe and exists.
static func icon(info: Dictionary) -> String:
	return _text(info, "icon")


## The summary as plain text: BBCode tags dropped (link text and list items kept), blank runs
## collapsed, cut at SUMMARY_LIMIT characters.
static func summary(info: Dictionary) -> String:
	var value: Variant = of(info).get("summary")
	return plain(str(value)) if value is String else ""


static func plain(source: String, limit: int = SUMMARY_LIMIT) -> String:
	var text: String = source.replace("\r\n", "\n").replace("\r", "\n")
	text = _image.sub(text, "", true)
	text = _item.sub(text, "\u2022 ", true)
	text = _tag.sub(text, "", true)
	var lines: PackedStringArray = PackedStringArray()
	var blank: bool = true
	for line: String in text.split("\n"):
		var trimmed: String = line.strip_edges()
		if trimmed.is_empty():
			if not blank:
				lines.append("")
			blank = true
		else:
			lines.append(trimmed)
			blank = false
	text = "\n".join(lines).strip_edges()
	if text.length() > limit:
		text = text.substr(0, limit).strip_edges() + "\u2026"
	return text


## Plain description from Steam or a local description file, limited in UTF-8 bytes.
static func description(source: String) -> String:
	var text: String = source.replace("\r\n", "\n").replace("\r", "\n")
	text = _image.sub(text, "", true)
	var blocks: RegEx = _compile(r"</?(?:p|div|br|li|ul|ol|h[1-6])(?:\s[^>]*)?/?>")
	text = blocks.sub(text, "\n", true)
	var html: RegEx = _compile(r"<[^>]*>")
	text = WorkshopPage.unescape(html.sub(text, "", true))
	text = plain(text, 1000000000)
	const LIMIT: int = 8192
	if text.to_utf8_buffer().size() <= LIMIT:
		return text
	var end: int = 0
	var bytes: int = 0
	while end < text.length():
		var count: int = text.substr(end, 1).to_utf8_buffer().size()
		if bytes + count > LIMIT - 3:
			break
		bytes += count
		end += 1
	var cut: String = text.left(end).strip_edges()
	var space: int = maxi(cut.rfind(" "), cut.rfind("\n"))
	if space > 0:
		cut = cut.left(space).strip_edges()
	return cut + "…"


## Read only named files in the mod root, in preference order.
static func local_description(root: String) -> String:
	var dir: DirAccess = DirAccess.open(root) if not root.is_empty() else null
	if dir == null:
		return ""
	var names: PackedStringArray = dir.get_files()
	names.sort()
	for wanted: String in ["readme.txt", "description.txt", "readme.md"]:
		for name: String in names:
			if name.to_lower() == wanted:
				var file: FileAccess = FileAccess.open(root.path_join(name), FileAccess.READ)
				if file == null:
					return ""
				return description(file.get_buffer(65536).get_string_from_utf8())
	return ""

class_name ModinfoView
extends RefCounted
## What a mod's eaw.modinfo says, as the launcher shows it. The mods service sends the whole file
## under `metadata.modinfo` of each record (game src/mods/record.cpp, chain.cpp). Every reader here
## returns "" when the field is absent or has the wrong type: absent modinfo shows nothing.

const SUMMARY_LIMIT: int = 600

## Steam BBCode tags that carry no text of their own. Tags that wrap content keep the content.
static var _tag: RegEx = _compile(r"\[/?(?:b|i|u|s|strike|h[1-6]|url|list|olist|quote|code|noparse|spoiler|hr|table|tr|th|td|img|previewyoutube|color|size|center|left|right|p)(?:=[^\]]*)?\]")
static var _item: RegEx = _compile(r"\[\*\]")


static func _compile(pattern: String) -> RegEx:
	var regex: RegEx = RegEx.new()
	regex.compile("(?i)" + pattern)
	return regex


## The modinfo object of one service record; {} when there is none.
static func of(info: Dictionary) -> Dictionary:
	var metadata: Variant = info.get("metadata")
	if metadata is Dictionary:
		var found: Variant = (metadata as Dictionary).get("modinfo")
		if found is Dictionary:
			return found
	return {}


static func _text(info: Dictionary, field: String) -> String:
	var value: Variant = of(info).get(field)
	return str(value).strip_edges() if value is String or value is int or value is float else ""


## The version text as the file has it. Records of the built-in layer carry no modinfo and keep a top-level version.
static func version(info: Dictionary) -> String:
	var text: String = _text(info, "version")
	if text.is_empty() and not info.has("metadata") and info.get("version") != null:
		return str(info.get("version")).strip_edges()
	return text


## The `icon` path exactly as written; ModIconFiles decides whether it is safe and exists.
static func icon(info: Dictionary) -> String:
	return _text(info, "icon")


## The summary as plain text: BBCode tags dropped (link text and list items kept), blank runs
## collapsed, cut at SUMMARY_LIMIT characters.
static func summary(info: Dictionary) -> String:
	return plain(_text(info, "summary"))


static func plain(source: String, limit: int = SUMMARY_LIMIT) -> String:
	var text: String = source.replace("\r\n", "\n").replace("\r", "\n")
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

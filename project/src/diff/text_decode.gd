class_name TextDecode
extends RefCounted
## Mod and game text files: whether the bytes are text at all, and their characters with one kind of line end.
## Files are not all UTF-8, so bytes that are not valid UTF-8 are read as Latin-1 (every byte one character).

## Names that are text without looking inside; anything else is judged by its content.
const TEXT_TYPES: PackedStringArray = ["lua", "xml", "txt", "ini", "cfg", "csv", "json", "md", "rc"]
const SNIFF_BYTES: int = 1024


static func is_text(path: String, raw: PackedByteArray) -> bool:
	if TEXT_TYPES.has(path.get_extension().to_lower()) or _utf16(raw):
		return true
	var head: PackedByteArray = raw.slice(0, SNIFF_BYTES)
	if head.find(0) >= 0:
		return false
	# A cut may split a character: judge up to the last plain byte.
	if raw.size() > SNIFF_BYTES:
		while not head.is_empty() and head[head.size() - 1] >= 0x80:
			head.resize(head.size() - 1)
	return _valid_utf8(head)


## A NUL byte outside UTF-16: not a text file, and decoding would stop there and hide what follows.
static func has_nul(raw: PackedByteArray) -> bool:
	return not _utf16(raw) and raw.find(0) >= 0


static func decode(raw: PackedByteArray) -> String:
	var text: String = ""
	if _utf16(raw):
		text = raw.get_string_from_utf16()
	else:
		var bytes: PackedByteArray = raw
		if raw.size() >= 3 and raw[0] == 0xEF and raw[1] == 0xBB and raw[2] == 0xBF:
			bytes = raw.slice(3)
		text = bytes.get_string_from_utf8() if _valid_utf8(bytes) else bytes.get_string_from_ascii()
	return text.trim_prefix(String.chr(0xFEFF)).replace("\r\n", "\n").replace("\r", "\n")


static func _utf16(raw: PackedByteArray) -> bool:
	return raw.size() >= 2 and ((raw[0] == 0xFF and raw[1] == 0xFE) or (raw[0] == 0xFE and raw[1] == 0xFF))


## Checked here because the engine's decoder logs an error for every bad byte instead of just refusing.
static func _valid_utf8(raw: PackedByteArray) -> bool:
	var size: int = raw.size()
	var at: int = 0
	while at < size:
		var lead: int = raw[at]
		if lead < 0x80:
			if lead == 0:
				return false
			at += 1
			continue
		var follow: int = 1 if lead >= 0xC2 and lead <= 0xDF else (2 if lead >= 0xE0 and lead <= 0xEF else (3 if lead >= 0xF0 and lead <= 0xF4 else -1))
		if follow < 0 or at + follow >= size:
			return false
		for step: int in range(1, follow + 1):
			if raw[at + step] & 0xC0 != 0x80:
				return false
		var second: int = raw[at + 1]
		if (lead == 0xE0 and second < 0xA0) or (lead == 0xED and second > 0x9F) or (lead == 0xF0 and second < 0x90) or (lead == 0xF4 and second > 0x8F):
			return false
		at += follow + 1
	return true

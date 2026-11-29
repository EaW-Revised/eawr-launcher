class_name ZipModCheck
extends RefCounted
## Checks a .zip before anything is written: reads only the zip's central directory (names, sizes, flags, file modes),
## so a symlink entry, a path that leaves the target, a size bomb or a zip with no mod in it is refused up front.

const MAX_ENTRIES: int = 20000
const MAX_FILE_BYTES: int = 1073741824
const MAX_TOTAL_BYTES: int = 8589934592
const MAX_NAME: int = 80
const MAX_MODINFO: int = 1048576
const EOCD_SIGNATURE: int = 0x06054b50
const CENTRAL_SIGNATURE: int = 0x02014b50
## Compression-ratio caps (uncompressed : compressed). A file or a whole zip below RATIO_FLOOR bytes is not judged by ratio.
const MAX_RATIO: int = 100
const RATIO_FLOOR: int = 1048576
## Windows device names: refused as a folder or file name, with or without an extension ("nul.txt" is the device too).
const RESERVED: PackedStringArray = ["con", "prn", "aux", "nul", "conin$", "conout$", "clock$",
	"com1", "com2", "com3", "com4", "com5", "com6", "com7", "com8", "com9",
	"lpt1", "lpt2", "lpt3", "lpt4", "lpt5", "lpt6", "lpt7", "lpt8", "lpt9"]


## {"ok": bool, "error": String, "name": folder name, "title": shown name, "entries": Array[Dictionary], "total": int,
## "compressed": int}.
## Each entry: {"zip": name inside the zip, "rel": path below the mod folder, "dir": bool, "size": int}.
static func check(zip_path: String) -> Dictionary:
	var listed: Dictionary = _list(zip_path)
	if not UpdateData.flag(listed["ok"]):
		return listed
	var raw: Array[Dictionary] = []
	for item: Variant in listed["entries"]:
		raw.append(item)
	var verdict: String = _entries_ok(raw)
	if not verdict.is_empty():
		return _fail(verdict)
	var located: Dictionary = _locate(raw, zip_path)
	if not UpdateData.flag(located["ok"]):
		return located
	var prefix: String = str(located["prefix"])
	var entries: Array[Dictionary] = []
	var total: int = 0
	var packed: int = 0
	for entry: Dictionary in raw:
		var path: String = str(entry["path"])
		if not path.begins_with(prefix) or path == prefix.trim_suffix("/"):
			continue
		var is_dir: bool = UpdateData.flag(entry["dir"])
		var size: int = UpdateData.integer(entry["size"])
		total += size
		packed += UpdateData.integer(entry["compressed"])
		entries.append({"zip": str(entry["zip"]), "rel": path.substr(prefix.length()), "dir": is_dir, "size": size})
	if total > MAX_TOTAL_BYTES:
		return _fail("The zip unpacks to more than 8 GB.")
	if total > RATIO_FLOOR and total > packed * MAX_RATIO:
		return _fail("The zip compresses suspiciously well (more than %d:1). Nothing was added." % MAX_RATIO)
	var title: String = _modinfo_title(zip_path, raw, prefix)
	var name: String = str(located["name"])
	return {"ok": true, "error": "", "name": name, "title": name if title.is_empty() else title, "entries": entries, "total": total, "compressed": packed}


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "name": "", "title": "", "entries": [], "total": 0, "compressed": 0}


## Reads the central directory. Entry: {"zip", "path" (no trailing slash), "dir", "size", "compressed"}; refuses links and odd entries.
static func _list(zip_path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(zip_path, FileAccess.READ)
	if file == null:
		return _fail("The zip cannot be opened.")
	var length: int = file.get_length()
	var tail: int = mini(length, 65557)
	file.seek(length - tail)
	var bytes: PackedByteArray = file.get_buffer(tail)
	var at: int = bytes.size() - 22
	while at >= 0 and bytes.decode_u32(at) != EOCD_SIGNATURE:
		at -= 1
	if at < 0:
		return _fail("This is not a readable zip.")
	var count: int = bytes.decode_u16(at + 10)
	var size: int = bytes.decode_u32(at + 12)
	var offset: int = bytes.decode_u32(at + 16)
	if count == 0xFFFF or size == 0xFFFFFFFF or offset == 0xFFFFFFFF:
		return _fail("Zip64 archives are not supported.")
	if count > MAX_ENTRIES:
		return _fail("The zip holds more than %d entries." % MAX_ENTRIES)
	if offset + size > length:
		return _fail("The zip is damaged.")
	file.seek(offset)
	var central: PackedByteArray = file.get_buffer(size)
	var entries: Array[Dictionary] = []
	var position: int = 0
	for _index: int in count:
		if position + 46 > central.size() or central.decode_u32(position) != CENTRAL_SIGNATURE:
			return _fail("The zip is damaged.")
		var made_by: int = central.decode_u16(position + 4)
		var flags: int = central.decode_u16(position + 8)
		var method: int = central.decode_u16(position + 10)
		var compressed: int = central.decode_u32(position + 20)
		var plain: int = central.decode_u32(position + 24)
		var name_length: int = central.decode_u16(position + 28)
		var extra_length: int = central.decode_u16(position + 30) + central.decode_u16(position + 32)
		var attributes: int = central.decode_u32(position + 38)
		var name_bytes: PackedByteArray = central.slice(position + 46, position + 46 + name_length)
		position += 46 + name_length + extra_length
		if position > central.size():
			return _fail("The zip is damaged.")
		var name: String = name_bytes.get_string_from_utf8()
		if name_bytes.has(0):
			return _fail("The zip holds a file name with a NUL character.")
		var refusal: String = _entry_refusal(name, name_bytes, flags, method, made_by, attributes, plain, compressed)
		if not refusal.is_empty():
			return _fail(refusal)
		var is_dir: bool = name.ends_with("/")
		entries.append({"zip": name, "path": name.trim_suffix("/"), "dir": is_dir, "size": 0 if is_dir else plain, "compressed": 0 if is_dir else compressed})
	return {"ok": true, "error": "", "entries": entries}


static func _entry_refusal(name: String, name_bytes: PackedByteArray, flags: int, method: int, made_by: int,
		attributes: int, plain: int, compressed: int) -> String:
	var shown: String = name.left(60)
	if flags & 1 != 0:
		return "The zip is password protected."
	if method != 0 and method != 8:
		return "The zip uses a compression this launcher cannot read (%s)." % shown
	if compressed == 0xFFFFFFFF or plain == 0xFFFFFFFF:
		return "A file in the zip is larger than 4 GB (%s)." % shown
	if plain > MAX_FILE_BYTES:
		return "A file in the zip is larger than 1 GB (%s)." % shown
	if plain > RATIO_FLOOR and plain > compressed * MAX_RATIO:
		return "A file in the zip compresses suspiciously well (more than %d:1): %s" % [MAX_RATIO, shown]
	if flags & 0x800 == 0:
		for byte: int in name_bytes:
			if byte >= 0x80:
				return "The zip has file names that are not UTF-8 (%s)." % shown
	if (made_by >> 8) == 3:
		var kind: int = (attributes >> 16) & 0xF000
		if kind != 0 and kind != 0x8000 and kind != 0x4000:
			return "The zip holds a link or special file (%s). Links are not allowed." % shown
	if attributes & 0x400 != 0:
		return "The zip holds a link or special file (%s). Links are not allowed." % shown
	return ""


## "" when every entry path is safe, else the reason. Absolute, drive, backslash, `..` and control characters are refused.
static func _entries_ok(entries: Array[Dictionary]) -> String:
	if entries.is_empty():
		return "The zip is empty."
	var seen: Dictionary = {}
	var total: int = 0
	for entry: Dictionary in entries:
		var path: String = str(entry["path"])
		if path.is_empty() or path.length() > 200 or path.begins_with("/") or path.contains("\\") or path.contains(":"):
			return "The zip holds a path that is not allowed (%s)." % path.left(60)
		if not UpdateRules.is_safe_relative(path):
			return "The zip holds a path that is not allowed (%s)." % path.left(60)
		for segment: String in path.split("/"):
			if is_reserved(segment):
				return "The zip holds a name Windows reserves for a device (%s)." % path.left(60)
		var lowered: String = path.to_lower()
		if seen.has(lowered):
			return "The zip lists the same file twice (%s)." % path.left(60)
		seen[lowered] = true
		total += UpdateData.integer(entry["size"])
	if total > MAX_TOTAL_BYTES:
		return "The zip unpacks to more than 8 GB."
	return ""


## Where the mod folder is: the zip root, or the single top folder that holds a Data folder or modinfo.json.
static func _locate(entries: Array[Dictionary], zip_path: String) -> Dictionary:
	if _holds_mod(entries, ""):
		var base: String = _clean_name(zip_path.get_file().get_basename())
		if base.is_empty():
			return _fail("The zip's file name cannot be used as a mod folder name.")
		return {"ok": true, "error": "", "prefix": "", "name": base}
	var tops: Dictionary = {}
	for entry: Dictionary in entries:
		var path: String = str(entry["path"])
		var slash: int = path.find("/")
		if slash > 0 or (slash < 0 and UpdateData.flag(entry["dir"])):
			tops[path.left(slash) if slash > 0 else path] = true
	var found: Array[String] = []
	for top: Variant in tops:
		if _holds_mod(entries, str(top) + "/"):
			found.append(str(top))
	if found.size() > 1:
		return _fail("The zip holds more than one mod. Add them one at a time.")
	if found.is_empty():
		return _fail("This zip does not look like a mod: no Data folder or modinfo.json found. Nothing was added.")
	var name: String = _clean_name(found[0])
	if name != found[0] or name.is_empty():
		return _fail("The mod folder name in the zip cannot be used (%s)." % found[0].left(60))
	return {"ok": true, "error": "", "prefix": found[0] + "/", "name": name}


static func _holds_mod(entries: Array[Dictionary], folder: String) -> bool:
	var prefix: String = folder.to_lower()
	for entry: Dictionary in entries:
		var path: String = str(entry["path"]).to_lower()
		if not path.begins_with(prefix):
			continue
		var rest: String = path.substr(prefix.length())
		if rest == "modinfo.json" and not UpdateData.flag(entry["dir"]):
			return true
		if (rest == "data" and UpdateData.flag(entry["dir"])) or rest.begins_with("data/"):
			return true
	return false


## True for a Windows device name (CON, PRN, AUX, NUL, COM1-9, LPT1-9, ...) with or without an extension or trailing
## spaces: "nul", "NUL.txt" and "com1.tar.gz" are all the device, never a file.
static func is_reserved(segment: String) -> bool:
	var stem: String = segment.get_slice(".", 0).rstrip(" ").to_lower()
	return RESERVED.has(stem)


## A folder name that is safe on Windows, or "".
static func _clean_name(raw: String) -> String:
	var kept: String = ""
	for index: int in raw.length():
		var code: int = raw.unicode_at(index)
		if code >= 32 and not '<>:"/\\|?*'.contains(raw[index]):
			kept += raw[index]
	kept = kept.strip_edges().rstrip(". ")
	if kept.is_empty() or kept.length() > MAX_NAME or kept.begins_with(".") or is_reserved(kept):
		return ""
	return kept


## The `name` of the mod's modinfo.json, or "" when there is none or it cannot be read.
static func _modinfo_title(zip_path: String, entries: Array[Dictionary], prefix: String) -> String:
	var wanted: String = ""
	for entry: Dictionary in entries:
		if str(entry["path"]).to_lower() == prefix.to_lower() + "modinfo.json" and not UpdateData.flag(entry["dir"]) and UpdateData.integer(entry["size"]) <= MAX_MODINFO:
			wanted = str(entry["zip"])
	if wanted.is_empty():
		return ""
	var reader: ZIPReader = ZIPReader.new()
	if reader.open(zip_path) != OK:
		return ""
	var parsed: Variant = JSON.parse_string(reader.read_file(wanted).get_string_from_utf8())
	reader.close()
	if parsed is Dictionary:
		var info: Dictionary = parsed
		var title: Variant = info.get("name")
		if title is String:
			var text: String = str(title).strip_edges()
			if not text.is_empty() and text.length() <= MAX_NAME:
				return text
	return ""

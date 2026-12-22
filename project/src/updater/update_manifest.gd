class_name UpdateManifest
extends RefCounted
## update-manifest.json (schema 1): per-file SHA-256 plus the archive hash. Strict: unknown schema, duplicate
## keys, unsafe paths, bad hashes, or a "signature" other than the reserved empty string are all rejected.
## The reserved "signature" slot is how a signed manifest can be added later without a new schema.

const SCHEMA: int = 1
const PROJECT: String = "eaw-revised"
const MAX_BYTES: int = 2097152
const MAX_FILES: int = 20000
const MAX_EXPANDED: int = 4294967296
const COMPONENTS: PackedStringArray = ["game", "launcher", "service", "layers"]
const CHANNELS: PackedStringArray = ["stable", "preview", "private"]


## {"ok": bool, "error": String, "manifest": Dictionary}. Tag and channel, when given, must match the listing.
static func parse(text: String, expected_tag: String = "", expected_channel: String = "") -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_BYTES:
		return _fail("manifest is too large")
	if has_duplicate_keys(text):
		return _fail("manifest has a duplicate key")
	var json: JSON = JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return _fail("manifest is not a JSON object")
	var data: Dictionary = json.data
	var checked: String = _check_header(data, expected_tag, expected_channel)
	if checked.is_empty():
		checked = _check_archive(data.get("archive"))
	if checked.is_empty():
		checked = _check_files(data.get("files"))
	if not checked.is_empty():
		return _fail(checked)
	return {"ok": true, "error": "", "manifest": data}


## The Linux sidecar (update-manifest-linux.json): the same header, `platform` "linux-x64", and ONE AppImage in
## `archive` (name ending .AppImage, size, SHA-256); no file list. Returned with an empty `files` so callers that
## read it as a manifest keep working; `image` is true. The macOS sidecar (update-manifest-macos.json) has the same
## form, with `platform` "macos-arm64" and the app's zip.
static func parse_image(text: String, expected_tag: String = "", expected_channel: String = "",
		platform: String = "linux-x64", suffix: String = ".AppImage") -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_BYTES:
		return _fail("manifest is too large")
	if has_duplicate_keys(text):
		return _fail("manifest has a duplicate key")
	var json: JSON = JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return _fail("manifest is not a JSON object")
	var data: Dictionary = json.data
	var checked: String = _check_header(data, expected_tag, expected_channel)
	if checked.is_empty() and data.get("platform") != platform:
		checked = "manifest is for another platform"
	if checked.is_empty() and data.has("files"):
		checked = "this manifest lists one download, not files"
	if checked.is_empty():
		checked = _check_archive(data.get("archive"), suffix)
	if not checked.is_empty():
		return _fail(checked)
	data["files"] = []
	data["image"] = true
	return {"ok": true, "error": "", "manifest": data}


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "manifest": {}}


static func _check_header(data: Dictionary, expected_tag: String, expected_channel: String) -> String:
	if not (data.get("schema") is float and UpdateData.integer(data["schema"]) == SCHEMA):
		return "unsupported manifest schema"
	if data.get("project") != PROJECT:
		return "manifest is for another project"
	for key: String in ["tag", "version", "channel", "build_id", "notes"]:
		if not data.get(key) is String:
			return "manifest field %s is missing" % key
	var tag: String = data["tag"]
	var is_kit: bool = str(data["channel"]) == "private"
	if is_kit != UpdateRules.is_kit_name(tag):
		return "manifest channel and tag do not agree"
	var tag_version: String = tag.trim_prefix(UpdateRules.KIT_PREFIX) if is_kit else tag
	if not UpdateVersion.is_valid(tag_version) or UpdateVersion.compare(tag_version, str(data["version"])) != 0:
		return "manifest tag and version do not agree"
	if is_kit and not UpdateRules.is_safe_name(tag):
		return "manifest tag is not a plain name"
	if not UpdateRules.is_safe_name(str(data["version"])) or not UpdateRules.is_safe_name(str(data["build_id"])):
		return "manifest version or build id is not a plain name"
	if not CHANNELS.has(str(data["channel"])):
		return "manifest channel is unknown"
	if not expected_tag.is_empty() and expected_tag != tag:
		return "manifest tag does not match the release"
	if not expected_channel.is_empty() and not UpdateRules.channel_accepts(expected_channel, str(data["channel"])):
		return "manifest channel does not match the release"
	if not (data.get("min_updater") is float and UpdateData.integer(data["min_updater"]) >= 1):
		return "manifest min_updater is missing"
	if data.has("signature") and data["signature"] != "":
		return "signed manifests are not supported by this launcher"
	return ""


static func _check_archive(archive_value: Variant, suffix: String = ".zip") -> String:
	if not archive_value is Dictionary:
		return "manifest archive is missing"
	var archive: Dictionary = archive_value
	if not (archive.get("name") is String and UpdateRules.is_safe_name(str(archive["name"])) and str(archive["name"]).ends_with(suffix)):
		return "manifest archive name is not valid"
	if not (archive.get("size") is float and UpdateData.number(archive["size"]) > 0 and UpdateData.number(archive["size"]) <= MAX_EXPANDED and UpdateData.number(archive["size"]) == floorf(UpdateData.number(archive["size"]))):
		return "manifest archive size is not valid"
	if not (archive.get("sha256") is String and UpdateRules.is_sha256(str(archive["sha256"]))):
		return "manifest archive hash is not valid"
	return ""


static func _check_files(files_value: Variant) -> String:
	var list: Array = UpdateData.list(files_value)
	if list.is_empty() or list.size() > MAX_FILES:
		return "manifest file list is missing or too long"
	var seen: Dictionary = {}
	var total: float = 0.0
	for entry: Variant in files_value:
		if not entry is Dictionary:
			return "manifest file entry is not an object"
		var file: Dictionary = entry
		var path: String = str(file.get("path", ""))
		if not file.get("path") is String or not UpdateRules.is_safe_relative(path):
			return "manifest file path is not safe: " + path.left(80)
		if seen.has(path.to_lower()):
			return "manifest repeats a file path: " + path.left(80)
		seen[path.to_lower()] = true
		if not (file.get("size") is float and UpdateData.number(file["size"]) >= 0 and UpdateData.number(file["size"]) == floorf(UpdateData.number(file["size"]))):
			return "manifest file size is not valid: " + path.left(80)
		total += UpdateData.number(file["size"])
		if not (file.get("sha256") is String and UpdateRules.is_sha256(str(file["sha256"]))):
			return "manifest file hash is not valid: " + path.left(80)
		if not (file.get("component") is String and COMPONENTS.has(str(file["component"]))):
			return "manifest file component is not valid: " + path.left(80)
	if total > MAX_EXPANDED:
		return "manifest expanded size is too large"
	return ""


## True when any JSON object in the text repeats a key (Godot's parser keeps the last one silently).
static func has_duplicate_keys(text: String) -> bool:
	var stack: Array[Dictionary] = []
	var length: int = text.length()
	var index: int = 0
	var expect_key: bool = false
	while index < length:
		var c: String = text[index]
		if c == '"':
			var end: int = index + 1
			while end < length and text[end] != '"':
				end += 2 if text[end] == "\\" else 1
			var literal: String = text.substr(index + 1, end - index - 1)
			if expect_key and not stack.is_empty():
				var seen: Dictionary = stack[stack.size() - 1]["keys"]
				if seen.has(literal):
					return true
				seen[literal] = true
				expect_key = false
			index = end
		elif c == "{":
			stack.append({"array": false, "keys": {}})
			expect_key = true
		elif c == "[":
			stack.append({"array": true, "keys": {}})
			expect_key = false
		elif c == "}" or c == "]":
			if not stack.is_empty():
				stack.pop_back()
			expect_key = false
		elif c == ",":
			expect_key = not stack.is_empty() and not UpdateData.flag(stack[stack.size() - 1]["array"])
		index += 1
	return false

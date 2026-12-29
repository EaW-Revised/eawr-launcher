class_name LayerNames
extends RefCounted
## One display-name rule for layers. Names stay local: only ids ever reach the service.
## Order: player rename > modinfo name > steamdata title (service) > known-chains > cached Steam title (hook) > "Workshop item <id>".

const SETTINGS_PATH: String = "user://launcher-settings.json"
const KNOWN_CHAINS_PATH: String = "res://data/known-chains.json"
const MAX_LENGTH: int = 80
const FORMAT_RANGES: Array[Vector2i] = [Vector2i(0xAD, 0xAD), Vector2i(0x600, 0x605), Vector2i(0x61C, 0x61C),
	Vector2i(0x6DD, 0x6DD), Vector2i(0x70F, 0x70F), Vector2i(0x890, 0x891), Vector2i(0x8E2, 0x8E2), Vector2i(0x180E, 0x180E),
	Vector2i(0x200B, 0x200F), Vector2i(0x202A, 0x202E), Vector2i(0x2060, 0x2064), Vector2i(0x2066, 0x206F),
	Vector2i(0xFEFF, 0xFEFF), Vector2i(0xFFF9, 0xFFFB), Vector2i(0x110BD, 0x110BD), Vector2i(0x110CD, 0x110CD),
	Vector2i(0x13430, 0x1343F), Vector2i(0x1BCA0, 0x1BCA3), Vector2i(0x1D173, 0x1D17A), Vector2i(0xE0001, 0xE0001),
	Vector2i(0xE0020, 0xE007F)]

## Filled from the local Steam title cache.
var cached_titles: Dictionary = {}
var _path: String
var _renames: Dictionary = {}
var _known: Dictionary = {}


func _init(settings_path: String = SETTINGS_PATH, known_path: String = KNOWN_CHAINS_PATH) -> void:
	_path = settings_path
	_load_known(known_path)
	_load_renames()


func max_instances() -> int:
	var raw: Variant = _document().get("max_instances", 4)
	var value: String = CountText.whole(raw) if raw is float else str(raw)  # JSON numbers parse as floats: str(6.0) is "6.0"
	return clampi(int(value), 1, 8) if value.is_valid_int() else 4


func instance_note_seen() -> bool:
	return _document().get("instance_note_seen", false) == true


func mark_instance_note_seen() -> bool:
	var document: Dictionary = _document()
	document["instance_note_seen"] = true
	return _write_document(document)


## The one-time "Mods run on a new engine" notice (issue 118) was acknowledged in this user profile.
func mod_notice_seen() -> bool:
	return _document().get("mod_notice_seen", false) == true


func mark_mod_notice_seen() -> bool:
	var document: Dictionary = _document()
	document["mod_notice_seen"] = true
	return _write_document(document)


func last_launched_profile() -> String:
	var value: Variant = _document().get("last_launched_profile")
	return value if value is String else ""


func remember_launched_profile(id: String) -> bool:
	var document: Dictionary = _document()
	document["last_launched_profile"] = id
	return _write_document(document)


## Per-launcher (not per-profile) setting; a missing or malformed value means OFF (the load check is opt-in).
func check_mods_before_playing() -> bool:
	var value: Variant = _document().get("check_mods_before_playing", false)
	return value is bool and value


func set_check_mods_before_playing(value: bool) -> bool:
	var document: Dictionary = _document()
	document["check_mods_before_playing"] = value
	return _write_document(document)


## Per-launcher; a missing or malformed value means shown.
func thread_warning_enabled() -> bool:
	return _document().get("warn_low_thread_count", true) != false


func set_thread_warning_enabled(value: bool) -> bool:
	var document: Dictionary = _document()
	document["warn_low_thread_count"] = value
	return _write_document(document)


## One top-level launcher setting (null when unset); other scripts own their keys' meaning (ManualFolders).
func setting(key: String) -> Variant:
	return _document().get(key)


func set_setting(key: String, value: Variant) -> bool:
	var document: Dictionary = _document()
	document[key] = value
	return _write_document(document)


## Window layout memory (column widths, split offsets, pop-out window rectangle), one JSON value per key.
func ui_value(key: String) -> Variant:
	var table: Variant = _document().get("ui")
	return ManagerState.object(table).get(key)


func set_ui_value(key: String, value: Variant) -> bool:
	var document: Dictionary = _document()
	var table: Dictionary = document["ui"] if document.get("ui") is Dictionary else {}
	table[key] = value
	document["ui"] = table
	return _write_document(document)


func display(key: String, service_name: String = "") -> String:
	var renamed: String = str(_renames.get(key, ""))
	if not renamed.is_empty():
		return renamed
	var id: String = workshop_id(key)
	var modinfo: String = service_name.strip_edges()
	if not modinfo.is_empty() and modinfo != "Workshop item " + id and modinfo != key:
		return modinfo
	if not id.is_empty():
		if _known.has(id):
			return str(_known[id])
		var title: String = str(cached_titles.get(id, ""))
		if not title.is_empty():
			return title
		return "Workshop item " + id
	# #98: a nameless local mod shows its folder name (`mods:Leaf` -> `Leaf`), never the raw key.
	return modinfo if not modinfo.is_empty() else PlayerWords.key_fallback(key)


func rename_of(key: String) -> String:
	return str(_renames.get(key, ""))


func has_local_name(key: String, service_name: String) -> bool:
	var id: String = workshop_id(key)
	var local: String = service_name.strip_edges()
	return has_rename(key) or _known.has(id) or (not local.is_empty() and local != key and local != "Workshop item " + id)


func has_rename(key: String) -> bool:
	return _renames.has(key)


func rename(key: String, name: String) -> bool:
	var clean: String = _clean(name)
	if key.is_empty():
		return false
	if clean.is_empty():
		return reset(key)
	if _renames.get(key, "") == clean:
		return true
	var previous: Variant = _renames.get(key)
	_renames[key] = clean
	if _save():
		return true
	_restore(key, previous)
	return false


func reset(key: String) -> bool:
	if not _renames.has(key):
		return true
	var previous: Variant = _renames[key]
	_renames.erase(key)
	if _save():
		return true
	_restore(key, previous)
	return false


func _restore(key: String, previous: Variant) -> void:
	if previous == null:
		_renames.erase(key)
	else:
		_renames[key] = previous


static func workshop_id(key: String) -> String:
	if not key.begins_with("workshop:"):
		return ""
	var id: String = key.trim_prefix("workshop:")
	for character: String in id:
		if character < "0" or character > "9":
			return ""
	return id


## Plain one-line text: control codes become spaces; invisible format characters (Unicode Cf: bidi overrides and
## isolates, zero-width spaces and joiners, BOM, soft hyphen, tags...) are dropped so a title cannot reorder or hide
## the text around it. Callers decode entities first (WorkshopPage), so "&#x202E;" is caught too.
static func _clean(name: String) -> String:
	var text: String = ""
	for character: String in name:
		var code: int = character.unicode_at(0)
		if code < 32 or (code >= 0x7F and code < 0xA0):
			text += " "
		elif not is_format_character(code):
			text += character
	return text.strip_edges().left(MAX_LENGTH).strip_edges()


## Unicode general category Cf (format), as listed in UnicodeData.txt.
static func is_format_character(code: int) -> bool:
	for range_pair: Vector2i in FORMAT_RANGES:
		if code >= range_pair.x and code <= range_pair.y:
			return true
	return false


func _load_known(path: String) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		var document: Dictionary = parsed
		for entry: Dictionary in ManagerState.rows(document.get("chains")):
			_known[str(entry.get("id", ""))] = str(entry.get("name", ""))


func _document() -> Dictionary:
	if not FileAccess.file_exists(_path):
		return {}
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(_path)) != OK or not json.data is Dictionary:
		return {}
	return json.data


func _load_renames() -> void:
	var names: Variant = _document().get("layer_names")
	if names is Dictionary:
		var table: Dictionary = names
		for key: Variant in table:
			var clean: String = _clean(str(table[key]))
			if not clean.is_empty():
				_renames[str(key)] = clean


func _save() -> bool:
	var document: Dictionary = _document()
	document["layer_names"] = _renames
	return _write_document(document)


func _write_document(document: Dictionary) -> bool:
	document["format"] = "eawr-launcher-settings"
	document["version"] = 1
	var temp: String = _path + ".tmp"
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(document, "\t"))
	file.close()
	return DirAccess.rename_absolute(temp, _path) == OK


func launch_arguments(id: String) -> String:
	var value: Variant = ManagerState.object(setting("launch_arguments")).get(id)
	return value if value is String else ""


func set_launch_arguments(id: String, text: String) -> bool:
	var document: Dictionary = _document()
	var table: Dictionary = ManagerState.object(document.get("launch_arguments"))
	if text.is_empty():
		if not table.erase(id):
			return true
	elif table.get(id) == text:
		return true
	else:
		table[id] = text
	document["launch_arguments"] = table
	return _write_document(document)

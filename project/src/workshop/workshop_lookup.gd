class_name WorkshopLookup
extends RefCounted
## Seven-day persisted titles remain usable offline, including stale entries after a failed refresh.

signal changed()
signal collection_ready(success: bool, children: Array[Dictionary])

const CACHE_PATH: String = "user://mods/workshop-cache.json"
const MAX_AGE: int = 7 * 24 * 60 * 60
var enabled: bool = true
var noted: bool = false
var failed: bool = false
var clock: Callable = func() -> int: return int(Time.get_unix_time_from_system())
var _settings_path: String
var _cache_path: String
var _cache: Dictionary = {}
var _attempted: Dictionary = {}
var _pending: PackedStringArray = []
## Items the Web API gave no title (result 9 and the like): their public page is read one at a time, same setting.
var _pages: PackedStringArray = []
var _collection_id: String = ""
var _transport: WorkshopTransport


func _init(transport: WorkshopTransport, settings_path: String = LayerNames.SETTINGS_PATH, cache_path: String = CACHE_PATH) -> void:
	_transport = transport
	_settings_path = settings_path
	_cache_path = cache_path
	var settings: Dictionary = _read(_settings_path)
	enabled = settings.get("steam_name_lookup", true) == true
	noted = settings.get("steam_name_note_seen", false) == true
	_cache = _read(_cache_path)
	_transport.completed.connect(_completed)
	_transport.collection_completed.connect(_collection_completed)
	_transport.page_completed.connect(_page_completed)


func titles() -> Dictionary:
	var result: Dictionary = {}
	for id: Variant in _cache:
		var entry: Dictionary = ManagerState.object(_cache[id])
		if entry.get("title") is String:
			result[str(id)] = entry["title"]
	return result


func descriptions() -> Dictionary:
	if not enabled:
		return {}
	var result: Dictionary = {}
	for id: Variant in _cache:
		var entry: Dictionary = ManagerState.object(_cache[id])
		if entry.get("description") is String:
			result["workshop:" + str(id)] = entry["description"]
	return result


func set_enabled(value: bool, acknowledge: bool = false) -> bool:
	var settings: Dictionary = _read(_settings_path)
	settings["steam_name_lookup"] = value
	settings["steam_name_note_seen"] = noted or acknowledge
	if not _write(_settings_path, settings):
		return false
	enabled = value
	noted = noted or acknowledge
	if not enabled:
		_pages.clear()
		_transport.cancel()
		for id: String in _pending:
			_attempted.erase(id)
		_pending.clear()
		if not _collection_id.is_empty():
			_collection_id = ""
			collection_ready.emit(false, ManagerState.rows([]))
		failed = false
	changed.emit()
	return true


func lookup(records: Array[Dictionary], _names: LayerNames, refresh: bool = false) -> void:
	if not enabled or not _pending.is_empty() or not _collection_id.is_empty():
		return
	if refresh:
		_attempted.clear()
		failed = false
	var ids: PackedStringArray = []
	var now: int = int(str(clock.call()))
	for record: Dictionary in records:
		var key: String = str(record.get("key", ""))
		var id: String = LayerNames.workshop_id(key)
		if id.is_empty() or _attempted.has(id) or ids.has(id):
			continue
		var entry: Dictionary = ManagerState.object(_cache.get(id))
		var fetched: int = int(str(entry.get("fetched_at", 0)))
		if not refresh and entry.has("description") and not str(entry.get("title", "")).is_empty() and now >= fetched and now - fetched < MAX_AGE:
			continue
		ids.append(id)
		if ids.size() == 100:
			break
	if ids.is_empty():
		return
	_pending = ids
	for id: String in ids:
		_attempted[id] = true
	_transport.request(ids)


func _completed(success: bool, details: Array[Dictionary]) -> void:
	if not enabled or _pending.is_empty():
		return
	var received: PackedStringArray = []
	var now: int = int(str(clock.call()))
	for detail: Dictionary in details:
		var id: String = str(detail.get("publishedfileid", ""))
		if success and _pending.has(id) and (int(str(detail.get("result", 0))) != 1 or not detail.get("title") is String):
			var checked: int = int(str(ManagerState.object(_cache.get(id)).get("page_checked_at", 0)))
			if not _pages.has(id) and not (now >= checked and now - checked < MAX_AGE):
				_pages.append(id)
			continue
		if not success or not _pending.has(id) or int(str(detail.get("result", 0))) != 1 or not detail.get("title") is String:
			continue
		var title: String = LayerNames._clean(str(detail["title"]))
		if title.is_empty():
			continue
		received.append(id)
		_cache[id] = {"title": title, "time_updated": detail.get("time_updated", 0), "fetched_at": int(str(clock.call())), "description": ModinfoView.description(str(detail.get("description", "")))}
	# Removed/private/missing items simply have no title; only a request failure needs a note.
	failed = not success
	_pending.clear()
	if not received.is_empty():
		_write(_cache_path, _cache)
	changed.emit()
	_next_page()


func _next_page() -> void:
	if enabled and not _pages.is_empty():
		_transport.request_page(_pages[0])


## A page title is cached like an API title (7 days); a page without one is remembered for 7 days too, so a
## private item's page is not read again every start.
func _page_completed(id: String, success: bool, html: String) -> void:
	if not enabled or _pages.is_empty() or _pages[0] != id:
		return
	_pages.remove_at(0)
	if success:
		var title: String = WorkshopPage.title(html)
		var now: int = int(str(clock.call()))
		var entry: Dictionary = ManagerState.object(_cache.get(id)).duplicate()
		entry["page_checked_at"] = now
		if not title.is_empty():
			entry["title"] = title
			entry["fetched_at"] = now
		_cache[id] = entry
		_write(_cache_path, _cache)
		if not title.is_empty():
			changed.emit()
	_next_page()


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed: JSON = JSON.new()
	if parsed.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	return ManagerState.object(parsed.data)


static func _write(path: String, document: Dictionary) -> bool:
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var file: FileAccess = FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(document, "\t"))
	file.close()
	return DirAccess.rename_absolute(path + ".tmp", path) == OK


func update_available(record: Dictionary) -> bool:
	var id: String = LayerNames.workshop_id(str(record.get("key", "")))
	var local: int = int(str(ManagerState.object(record.get("fingerprint")).get("time_updated", 0)))
	var remote: int = int(str(ManagerState.object(_cache.get(id)).get("time_updated", 0)))
	return not id.is_empty() and local > 0 and remote > local


func import_collection(value: String) -> bool:
	var id: String = collection_id(value)
	if not enabled or id.is_empty() or not _pending.is_empty() or not _collection_id.is_empty():
		return false
	_collection_id = id
	_transport.request_collection(id)
	return true


static func collection_id(value: String) -> String:
	var text: String = value.strip_edges()
	var pattern: RegEx = RegEx.new()
	pattern.compile("^(?:https://steamcommunity[.]com/(?:sharedfiles|workshop)/filedetails/\\?id=)?([0-9]+)(?:&[^\\s]*)?$")
	var found: RegExMatch = pattern.search(text)
	if found == null:
		return ""
	var id: String = found.get_string(1)
	return id if id.length() <= 20 and not id.lstrip("0").is_empty() else ""


func _collection_completed(success: bool, details: Array[Dictionary]) -> void:
	if not enabled or _collection_id.is_empty():
		return
	var id: String = _collection_id
	_collection_id = ""
	for detail: Dictionary in details:
		if success and str(detail.get("publishedfileid", "")) == id and int(str(detail.get("result", 0))) == 1 and detail.get("children") is Array:
			collection_ready.emit(true, ManagerState.rows(detail["children"]))
			return
	collection_ready.emit(false, ManagerState.rows([]))

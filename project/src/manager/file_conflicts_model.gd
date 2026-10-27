class_name FileConflictsModel
extends RefCounted
## Pages finished service rows. No asset access, winner selection or digest computation.

signal changed()

const PAGE_SIZE: int = 100
const MAX_PAGES: int = 64

var contributions: bool = false
var client: ModsServiceClient
var load_check: LoadCheckModel
var profile_id: String = ""
var filters: Dictionary = defaults()
var rows: Array[Dictionary] = []
var layers: Array[Dictionary] = []
var total: int = 0
var ready: bool = false
var pending: bool = false
var requires_loadcheck: bool = false
var note: String = "Select a profile to inspect file conflicts."
var next_cursor: String = ""
var page: int = 0
var settings_directory: String = "user://launcher/file-conflicts"
var _signature: String = ""
var _blocked: bool = true
var _request: int = -1
var _queried: bool = false
var _sent_cursor: String = ""
var _history: Array[String] = [""]


func _init(service: ModsServiceClient, check_model: LoadCheckModel, layer_files: bool = false) -> void:
	contributions = layer_files
	if contributions:
		settings_directory = "user://launcher/file-contributions"
	filters = _normalize({})
	client = service
	load_check = check_model
	client.response_received.connect(_response)
	client.request_failed.connect(_failed)


static func defaults() -> Dictionary:
	return {"layer": "", "role": "either", "type": "", "path": "", "conflicts_only": true, "hide_identical": false}


func available() -> bool:
	var protocol: Dictionary = ManagerState.object(client.hello_result.get("protocol"))
	return int(str(protocol.get("minor", 0))) >= 4 and client.has_capability("files.page")


func sync(profile: Dictionary, blocked: bool, dirty: bool) -> void:
	var previous_note: String = note
	var previously_blocked: bool = _blocked
	var id: String = str(profile.get("id", ""))
	var signature: String = id + JSON.stringify(profile.get("layers", []))
	var now_blocked: bool = blocked or dirty or load_check.active or id.is_empty() or client.state != ModsServiceClient.State.READY
	var invalidate: bool = signature != _signature or (now_blocked and not _blocked)
	if id != profile_id:
		profile_id = id
		filters = _read_filters()
		if contributions and str(filters.get("layer", "")).is_empty():
			var saved_layers: Array[Dictionary] = ManagerState.rows(profile.get("layers"))
			filters["layer"] = str(saved_layers[0].get("key", "base")) if not saved_layers.is_empty() else "base"
	if invalidate:
		_signature = signature
		_reset()
	_blocked = now_blocked
	if not available():
		note = "Update the game to see %s (requires service protocol 1.4)." % _subject()
	elif id.is_empty():
		note = "Select a profile to inspect %s." % _subject()
	elif load_check.active:
		note = "Layer files will refresh when the load check finishes." if contributions else "File conflicts will refresh when the load check finishes."
	elif dirty:
		note = "Save or revert the load order to inspect its %s." % _subject()
	elif blocked:
		note = "Waiting for the selected profile."
	elif client.state != ModsServiceClient.State.READY:
		note = "The EAWR service is not connected."
	elif not _queried:
		_query("")
		return
	if invalidate or note != previous_note or _blocked != previously_blocked:
		changed.emit()


func apply_filters(value: Dictionary) -> void:
	filters = _normalize(value)
	var warning: String = "" if _write_filters() == OK else "Filters could not be saved. "
	_reset()
	if can_query():
		_query("")
	note = warning + note
	changed.emit()


func can_query() -> bool:
	return available() and not _blocked and not load_check.active and not profile_id.is_empty() \
		and client.state == ModsServiceClient.State.READY


func refresh() -> void:
	if not can_query() or pending:
		return
	_reset()
	_query("")


func next_page() -> void:
	if not can_query() or pending or next_cursor.is_empty() or page + 1 >= MAX_PAGES:
		return
	_history.resize(page + 1)
	_history.append(next_cursor)
	page += 1
	_query(_history[page])


func previous_page() -> void:
	if not can_query() or pending or page == 0:
		return
	page -= 1
	_query(_history[page])


func layer_totals(key: String) -> Dictionary:
	if not ready:
		return {}
	for layer: Dictionary in layers:
		if str(layer.get("key", "")) == key:
			return layer
	return {}


static func flags(totals: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if int(str(totals.get("wins", 0))) > 0:
		parts.append("+%s" % int(str(totals["wins"])))
	if int(str(totals.get("loses", 0))) > 0:
		parts.append("−%s" % int(str(totals["loses"])))
	if int(str(totals.get("only", 0))) > 0:
		parts.append("only %s" % int(str(totals["only"])))
	return " ".join(parts)


static func counts_text(totals: Dictionary) -> String:
	return "Files: %s | Wins: %s | Loses: %s | Only: %s" % [
		int(str(totals.get("files", 0))), int(str(totals.get("wins", 0))), int(str(totals.get("loses", 0))), int(str(totals.get("only", 0)))]


func _reset() -> void:
	_request = -1 # The client may deliver abandoned requests; their ids cannot update this view.
	_sent_cursor = ""
	pending = false
	_queried = false
	ready = false
	requires_loadcheck = false
	rows.clear()
	layers.clear()
	total = 0
	next_cursor = ""
	page = 0
	_history = [""]


func _query(cursor: String) -> void:
	if not can_query():
		return
	var params: Dictionary = {"profile": profile_id, "limit": PAGE_SIZE, "filters": filters.duplicate(true)}
	if not cursor.is_empty():
		params["cursor"] = cursor
	_sent_cursor = cursor
	_queried = true
	pending = true
	note = "Loading %s..." % _subject()
	_request = client.request("files.page", params)
	if _request < 0:
		pending = false
		note = "Could not request %s." % _subject()
	changed.emit()


func _response(id: int, method: String, result: Dictionary) -> void:
	if method != "files.page" or id != _request:
		return
	_request = -1
	pending = false
	if not can_query():
		return
	ready = result.get("ready", false) == true
	requires_loadcheck = result.get("requires_loadcheck", false) == true
	rows = ManagerState.rows(result.get("rows") if ready else null)
	layers = ManagerState.rows(result.get("layers") if ready else null)
	total = int(str(result.get("total", 0))) if ready else 0
	next_cursor = str(result["next_cursor"]) if ready and result.get("next_cursor") is String else ""
	if not next_cursor.is_empty() and _history.slice(0, page + 1).has(next_cursor):
		next_cursor = ""
		note = "The service repeated a page cursor. Refresh %s to start again." % _subject()
	elif ready:
		note = "%s matching paths — page %s" % [total, page + 1]
		if page + 1 >= MAX_PAGES and not next_cursor.is_empty():
			note += ". Refine the filters or refresh to start again."
	else:
		note = "Run the load check to see %s." % _subject()
	changed.emit()


func _failed(id: int, method: String, code: String, message: String, _data: Dictionary) -> void:
	if method != "files.page" or id != _request:
		return
	var restart: bool = code == "EAWR-MODS-SVC-0005" and not _sent_cursor.is_empty() and can_query()
	_reset()
	if restart:
		_query("") # A rejected first page has no cursor, so a second rejection cannot loop.
		return
	_queried = true
	note = code + ": " + message + (". Refresh to start again." if code == "EAWR-MODS-SVC-0005" else "")
	changed.emit()


static func _valid_filters(value: Dictionary) -> Dictionary:
	var clean: Dictionary = defaults()
	for key: String in ["layer", "role", "type", "path"]:
		if value.get(key) is String:
			clean[key] = str(value[key])
	if not ["winner", "loser", "either"].has(clean["role"]):
		clean["role"] = "either"
	for key: String in ["conflicts_only", "hide_identical"]:
		if value.get(key) is bool:
			clean[key] = value[key]
	return clean


func _subject() -> String:
	return "layer files" if contributions else "file conflicts"


func _normalize(value: Dictionary) -> Dictionary:
	var clean: Dictionary = _valid_filters(value)
	if contributions:
		clean["role"] = "either"
		clean["conflicts_only"] = false
		clean["hide_identical"] = false
	return clean


func _settings_path() -> String:
	return settings_directory.path_join(profile_id.sha256_text() + ".json")


func _read_filters() -> Dictionary:
	if profile_id.is_empty() or not FileAccess.file_exists(_settings_path()):
		return _normalize({})
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(_settings_path())) != OK or not json.data is Dictionary:
		return _normalize({})
	return _normalize(ManagerState.object(json.data))


func _write_filters() -> Error:
	if profile_id.is_empty():
		return ERR_INVALID_PARAMETER
	var error: Error = DirAccess.make_dir_recursive_absolute(settings_directory)
	if error != OK:
		return error
	var file: FileAccess = FileAccess.open(_settings_path() + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(filters))
	file.flush()
	error = file.get_error()
	file.close()
	return DirAccess.rename_absolute(_settings_path() + ".tmp", _settings_path()) if error == OK else error

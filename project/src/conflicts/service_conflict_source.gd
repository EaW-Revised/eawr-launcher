class_name ServiceConflictSource
extends ConflictSource
## ConflictSource filled from the mods service (protocol 1.18: conflicts.overview and conflicts.page). The service
## decides every winner, loser and never-read file; this only asks, pages and words the answers.

const METHOD: String = "conflicts.overview"
const PAGE_METHOD: String = "conflicts.page"
const PAGE_SIZE: int = 2000
## The service's section names for ConflictSource.SECTIONS.
const WIRE: Dictionary = {"wins": "wins", "loses": "loses", "dead": "never_read", "only": "no_conflicts"}
const FIXED_NAMES: Dictionary = {"base": "Empire at War", "expansion": "Forces of Corruption", "builtin:revised": "Revised",
	"slot:patch.meg": "Patch.meg", "slot:patch2.meg": "Patch2.meg", "slot:64patch.meg": "64Patch.meg"}

## Held weakly: the model holds this source.
var model: ManagerModel:
	get:
		var state: ManagerModel = _model.get_ref()
		return state
var _model: WeakRef
var ready: bool = false
## The service answered "not ready": only a load check run by hand builds the index.
var needs_check: bool = false
var note: String = ""
var overview: Dictionary = {}
var _profile: String = ""
var _signature: String = ""
var _rows: Dictionary = {}
var _pairs: Dictionary = {}
var _entries: Dictionary = {}
var _asked: Dictionary = {}
var _waiting: Dictionary = {}


func _init(state: ManagerModel) -> void:
	_model = weakref(state)
	model.client.response_received.connect(_response)
	model.client.request_failed.connect(_failed)


func available() -> bool:
	return model.client.has_capability(METHOD)


## Asks again when the profile, its saved order or the load check changed. Nothing is asked of a draft.
func sync(dirty: bool) -> void:
	var id: String = str(model.selected.get("id", ""))
	var usable: bool = available() and not id.is_empty() and not dirty and model.client.state == ModsServiceClient.State.READY
	var signature: String = "%s|%s|%s|%s" % [id, JSON.stringify(model.selected.get("layers", [])), model.load_check.last_run, usable]
	if signature == _signature:
		return
	_signature = signature
	_forget()
	_profile = id
	if not usable:
		note = "Save or revert the load order to see its files." if dirty else ""
		changed.emit()
		return
	note = "Reading the file index..."
	_send(METHOD, {"profile": id}, {"kind": "overview"})
	changed.emit()


func layers() -> Array[String]:
	var mods: Array[String] = []
	var patches: Array[String] = []
	for row: Dictionary in ManagerState.rows(overview.get("rows")):
		if row.get("kind") == "mod":
			mods.push_front(str(row.get("row", ""))) # the list shows the weakest on top
		elif row.get("kind") == "patch":
			patches.push_front(str(row.get("row", "")))
	return mods + patches


func layer_name(key: String) -> String:
	return str(FIXED_NAMES[key]) if FIXED_NAMES.has(key) else model.label_for_key(key)


## The entries of one section; the first call asks for them and `changed` says when they are in.
func entries(layer: String, section: String) -> Array[Dictionary]:
	var key: String = layer + "|" + section
	if ready and not _asked.has(key) and _rows.has(layer):
		_asked[key] = true
		_entries[key] = []
		var count: int = int(str(ManagerState.object(_rows[layer]).get(WIRE[section], 0)))
		if count > 0:
			_page(layer, section, "")
	var result: Array[Dictionary] = []
	var found: Array = _entries.get(key, [])
	result.assign(found)
	return result


## Files `winner` takes from `loser`, the never-read ones included.
func beats(winner: String, loser: String) -> int:
	var pair: Dictionary = ManagerState.object(_pairs.get(winner + "|" + loser))
	return int(str(pair.get("files", 0))) + int(str(pair.get("never_read", 0)))


func never_read_because(cause: String, victim: String) -> int:
	return int(str(ManagerState.object(_pairs.get(cause + "|" + victim)).get("never_read", 0)))


func nothing_read(key: String) -> bool:
	return ManagerState.object(_rows.get(key)).get("nothing_read", false) == true


## The official patch rows, weakest first: {row, name, holder, files, stand_in, replaced}.
func patch_rows() -> Array[Dictionary]:
	var result: Array[Dictionary] = ManagerState.rows(overview.get("patches"))
	result.reverse()
	return result


## "Config.meg: 453 files, not used at all" lines for a row's tooltip.
func skipped_archives(key: String) -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	for archive: Dictionary in ManagerState.rows(ManagerState.object(_rows.get(key)).get("never_read_archives")):
		lines.append("%s: %s files never read (%s)" % [archive.get("archive", ""), int(str(archive.get("files", 0))),
			reason_text(str(archive.get("reason", "")), str(archive.get("cause", "")), str(archive.get("archive", "")))])
	return lines


func reason_text(reason: String, cause: String, archive: String) -> String:
	var who: String = layer_name(cause) if not cause.is_empty() else ""
	match reason:
		"replaced": return "%s's %s is used instead" % [who, archive]
		"unlisted": return "no file list in use names it"
		"list": return "%s's file lists no longer name it" % who
	return ""


## One wire item of `section` as a ConflictSource entry.
func entry_of(item: Dictionary, section: String) -> Dictionary:
	var other: String = _text(item.get("other"))
	var archive: String = _text(item.get("archive"))
	var reason: String = ""
	var skipped: String = ""
	if section == "dead":
		var why: String = str(item.get("reason", ""))
		var cause: String = _text(item.get("cause"))
		reason = reason_text(why, cause, archive)
		skipped = archive if why != "list" else ""
		other = cause
	elif section == "loses" and not archive.is_empty() and _text(item.get("other_archive")).is_empty():
		reason = "its loose file beats this %s" % archive
	return {"path": str(item.get("path", "")), "copy_id": str(item.get("copy_id", "")), "size": item.get("size", 0), "other": other,
		"other_copy_id": _text(item.get("other_copy_id")), "other_size": item.get("other_size", 0),
		"other_note": _text(item.get("other_archive")), "reason": reason, "archive": skipped, "identical": item.get("identical", false) == true}


static func _text(value: Variant) -> String:
	return "" if value == null else str(value)


func _page(layer: String, section: String, cursor: String) -> void:
	var params: Dictionary = {"profile": _profile, "row": layer, "section": WIRE[section], "limit": PAGE_SIZE}
	if not cursor.is_empty():
		params["cursor"] = cursor
	_send(PAGE_METHOD, params, {"kind": "page", "layer": layer, "section": section})


func _send(method: String, params: Dictionary, what: Dictionary) -> void:
	var id: int = model.client.request(method, params)
	if id > 0:
		_waiting[id] = what


func _forget() -> void:
	ready = false
	needs_check = false
	note = ""
	overview = {}
	_rows.clear()
	_pairs.clear()
	_entries.clear()
	_asked.clear()
	_waiting.clear()


func _response(id: int, _method: String, result: Dictionary) -> void:
	if not _waiting.has(id):
		return
	var what: Dictionary = _waiting[id]
	_waiting.erase(id)
	if what["kind"] == "overview":
		if result.get("ready", false) != true:
			needs_check = true
			note = "Run the load check to see which files are used."
		else:
			overview = result
			ready = true
			note = ""
			for row: Dictionary in ManagerState.rows(result.get("rows")):
				_rows[str(row.get("row", ""))] = row
			for pair: Dictionary in ManagerState.rows(result.get("pairs")):
				_pairs["%s|%s" % [pair.get("winner", ""), pair.get("loser", "")]] = pair
		changed.emit()
		return
	var key: String = "%s|%s" % [what["layer"], what["section"]]
	var list: Array = _entries.get(key, [])
	for item: Dictionary in ManagerState.rows(result.get("items")):
		list.append(entry_of(item, str(what["section"])))
	_entries[key] = list
	var next: String = _text(result.get("next_cursor"))
	if next.is_empty():
		changed.emit()
	else:
		_page(str(what["layer"]), str(what["section"]), next)


func _failed(id: int, _method: String, _code: String, message: String, _data: Dictionary) -> void:
	if not _waiting.has(id):
		return
	_waiting.erase(id)
	note = "The file index could not be read: " + message
	changed.emit()

class_name ServiceConflictSource
extends ConflictSource
## ConflictSource filled from the mods service (protocol 1.18: conflicts.overview and conflicts.page; patched files 1.21). The service
## decides which copy the game loads and what each row's copy beats and loses to; this asks, pages and words the
## answers. The service pairs a row with the NEXT weaker or stronger copy, so the rule here is: a row is shown beside
## the copy the game loads, or, when its own copy is that one, beside the next copy it beats.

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
var _done: Dictionary = {}
## Requests the service refused or never answered: "layer|section", or "overview".
var _bad: Dictionary = {}
## "layer|section" -> entries after the rule above; dropped whenever another section arrives.
var _shown: Dictionary = {}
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


func failed() -> bool:
	return not _bad.is_empty()


## Asks for everything again at the next sync.
func retry() -> void:
	_signature = ""


## "loading" while entries(layer, section) is not complete, "failed" when it will not become so, else "".
func state(layer: String, section: String) -> String:
	if not ready or not _rows.has(layer):
		return ""
	var key: String = layer + "|" + section
	if section == "wins" or section == "loses":
		if _shown.has(key):
			return ""
		return "failed" if failed() else "loading"
	if _bad.has(key):
		return "failed"
	return "loading" if _asked.has(key) and not _done.has(key) else ""


## The entries of one section; the first call asks for them and `changed` says when they are in. "Wins over" holds
## only files whose loaded copy is this row's; "Loses to" names the mod whose copy the game loads.
func entries(layer: String, section: String) -> Array[Dictionary]:
	if section != "wins" and section != "loses":
		return _paged(layer, section)
	var key: String = layer + "|" + section
	var shown: Variant = _shown.get(key)
	if shown == null:
		shown = _wins(layer) if section == "wins" else _loses(layer)
		if shown == null:
			return [] # nothing is shown until the winner is known
		_shown[key] = shown
	var rows: Array = shown
	var result: Array[Dictionary] = []
	result.assign(rows)
	return result


## Null until every section that names the winner is in.
func _wins(layer: String) -> Variant:
	var all: Array[Dictionary] = _paged(layer, "wins")
	var lost: Array[Dictionary] = _paged(layer, "loses")
	var dead: Array[Dictionary] = _paged(layer, "dead")
	if not (_complete(layer, "wins") and _complete(layer, "loses") and _complete(layer, "dead")):
		return null
	var not_loaded: Dictionary = {}
	for entry: Dictionary in lost:
		if not PatchWords.partial(entry): # a stronger patch took single values; the rest of this row's patch is loaded
			not_loaded[entry["path"]] = true
	for entry: Dictionary in dead:
		if entry.get("dropped", false) == true:
			not_loaded[entry["path"]] = true
	return all.filter(func(entry: Dictionary) -> bool: return not not_loaded.has(entry["path"]))


## Follows each file from the next stronger row to the next until no stronger one is left: that copy is loaded. A file that
## several patches change has a row for each of them, the strongest first (the service sends that one last).
func _loses(layer: String) -> Variant:
	var all: Array[Dictionary] = _paged(layer, "loses")
	var complete: bool = _complete(layer, "loses")
	if not complete:
		return null
	var stronger: Dictionary = {} # row -> {path: its own "loses" entry}
	var result: Array[Dictionary] = []
	var replaced: Dictionary = {} # paths a full copy takes: what single patches take there does not matter
	for entry: Dictionary in all:
		if not PatchWords.partial(entry):
			replaced[entry["path"]] = true
	var first: int = 0 # row of the same path
	for entry: Dictionary in all:
		if PatchWords.partial(entry) and replaced.has(entry["path"]):
			continue
		if result.is_empty() or result.back()["path"] != entry["path"]:
			first = result.size()
		var top: Dictionary = entry
		var same: bool = entry["identical"]
		var seen: Dictionary = {layer: true}
		while not seen.has(top["other"]):
			var row: String = top["other"]
			seen[row] = true
			if int(str(ManagerState.object(_rows.get(row)).get("loses", 0))) == 0:
				break
			if not stronger.has(row):
				var theirs: Array[Dictionary] = _paged(row, "loses")
				complete = _complete(row, "loses") and complete
				var by_path: Dictionary = {}
				for their: Dictionary in theirs:
					if not PatchWords.partial(their):
						by_path[their["path"]] = their
				stronger[row] = by_path
			var by: Dictionary = stronger[row]
			if PatchWords.partial(entry) or not by.has(entry["path"]):
				break
			top = by[entry["path"]]
			same = same and top["identical"] == true
		if top == entry:
			result.insert(first, entry)
			continue
		var moved: Dictionary = entry.duplicate()
		for field: String in ["other", "other_copy_id", "other_size", "other_note", "other_patches"]:
			moved[field] = top[field]
		if PatchWords.patched(moved):
			moved["reason"] = PatchWords.reason("loses", moved, layer)
			same = false
		elif PatchWords.patched(entry): # a full copy is loaded, so the patch between the two does nothing
			var idle: Array[Dictionary] = PatchWords.other_patches(entry)
			var above: Dictionary = _row_with(result, first, str(moved["other"]))
			if not above.is_empty(): # below another idle patch of the same file
				var known: Array[Dictionary] = ManagerState.rows(above.get("idle"))
				idle.append_array(known)
				above["idle"] = idle
				above["reason"] = PatchWords.overruled(idle)
				continue
			moved["idle"] = idle
			moved["reason"] = PatchWords.overruled(idle)
		# Byte identity is only known pair by pair; "far" rows are compared again against the loaded copy.
		moved["identical"] = same
		moved["far"] = true
		result.insert(first, moved)
	return result if complete else null


static func _row_with(rows: Array[Dictionary], from: int, other: String) -> Dictionary:
	for index: int in range(from, rows.size()):
		if rows[index]["other"] == other:
			return rows[index]
	return {}


func _complete(layer: String, section: String) -> bool:
	return _done.has(layer + "|" + section)


func _paged(layer: String, section: String) -> Array[Dictionary]:
	var key: String = layer + "|" + section
	if ready and not _asked.has(key) and _rows.has(layer):
		_asked[key] = true
		_entries[key] = []
		var count: int = int(str(ManagerState.object(_rows[layer]).get(WIRE[section], 0)))
		if count > 0:
			_page(layer, section, "")
		else:
			_done[key] = true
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


## One wire item of `section` of row `layer` as a ConflictSource entry.
func entry_of(item: Dictionary, section: String, layer: String = "") -> Dictionary:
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
	var by_patch: String = PatchWords.reason(section, {"patches": item.get("patches"), "other_patches": item.get("other_patches"),
		"partial": item.get("partial"), "other": other}, layer)
	if not by_patch.is_empty():
		reason = by_patch
	return {"path": str(item.get("path", "")), "copy_id": str(item.get("copy_id", "")), "size": item.get("size", 0), "other": other,
		"other_copy_id": _text(item.get("other_copy_id")), "other_size": item.get("other_size", 0),
		"other_note": _text(item.get("other_archive")), "reason": reason, "archive": skipped,
		"identical": item.get("identical", false) == true and not PatchWords.patched(item),
		"patches": item.get("patches"), "other_patches": item.get("other_patches"), "partial": PatchWords.partial(item),
		# A file the list in use no longer names: this row's copy is not the loaded one, though it heads the chain.
		"dropped": section == "dead" and str(item.get("reason", "")) == "list"}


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
	else:
		_lost(what, "the mods service is not connected")


func _lost(what: Dictionary, message: String) -> void:
	_bad["overview" if what["kind"] == "overview" else "%s|%s" % [what["layer"], what["section"]]] = true
	note = "The file list could not be loaded: " + message


func _forget() -> void:
	ready = false
	needs_check = false
	note = ""
	overview = {}
	_rows.clear()
	_pairs.clear()
	_entries.clear()
	_asked.clear()
	_done.clear()
	_shown.clear()
	_bad.clear()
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
		list.append(entry_of(item, str(what["section"]), str(what["layer"])))
	_entries[key] = list
	var next: String = _text(result.get("next_cursor"))
	if next.is_empty():
		_done[key] = true
		_shown.clear()
		_settled()
	else:
		_page(str(what["layer"]), str(what["section"]), next)


func _failed(id: int, _method: String, _code: String, message: String, _data: Dictionary) -> void:
	if not _waiting.has(id):
		return
	var what: Dictionary = _waiting[id]
	_waiting.erase(id)
	_lost(what, message)
	_settled()


## Says so once no answer is outstanding: a view built again for every section of every row would stall.
func _settled() -> void:
	if _waiting.is_empty():
		changed.emit()

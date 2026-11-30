class_name RecordsModel
extends RefCounted
## Presents the service's record pages and details without resolving XML.

signal changed()

const PAGE_SIZE: int = 100
var client: ModsServiceClient
var profile_id: String = ""
var rows: Array[Dictionary] = []
var counts: Dictionary = {}
var total: int = 0
## Layer keys, lowest priority (base) first, as the service lists them in the index.
var layer_order: Array[String] = []
## 0..1 while the service builds the index; -1 when no build runs.
var progress: float = -1.0
var detail: Dictionary = {}
var note: String = "Select a profile."
var pending: bool = false
var page: int = 0
var next_cursor: String = ""
## Active service filters; only keys that narrow the result are present (object, tag, changed_by_layer,
## several_mods_same_tag, dropped).
var filters: Dictionary = {}
## Total of the unfiltered index, -1 until an unfiltered page arrived ("N of M objects").
var unfiltered_total: int = -1
## `<id>|<category>` of the record shown in `detail`; empty when none.
var selected_key: String = ""
var _history: Array[String] = [""]
var _index_request: int = -1
var _detail_request: int = -1
var _discard_index: bool = false
var _discard_detail: bool = false
var _cancel_sent: bool = false
var _queued_index: bool = false
var _queued_cursor: String = ""
var _queued_select: Dictionary = {}
var _filter_changed: bool = false
var _signature: String = ""
var _blocked: bool = true
## Tags gathered so far while a size-capped `records.get` answer is fetched slice by slice (protocol 1.11).
var _detail_slices: Dictionary = {}
var _detail_row: Dictionary = {}
var _slice_count: int = 0
var _queued_fresh: bool = false


func _init(service: ModsServiceClient) -> void:
	client = service
	client.response_received.connect(_response)
	client.request_failed.connect(_failed)
	client.event_received.connect(_event)


func available() -> bool:
	var protocol: Dictionary = ManagerState.object(client.hello_result.get("protocol"))
	return int(str(protocol.get("major", 0))) == 1 and int(str(protocol.get("minor", 0))) >= 9 \
		and client.has_capability("records.index") and client.has_capability("records.get") \
		and client.has_capability("records.cancel")


func sync(profile: Dictionary, blocked: bool) -> void:
	var id: String = str(profile.get("id", ""))
	var signature: String = id + JSON.stringify(profile.get("layers", []))
	var new_blocked: bool = blocked or id.is_empty() or client.state != ModsServiceClient.State.READY
	if signature != _signature or (new_blocked and not _blocked):
		_abandon_requests()
		pending = false
		rows.clear()
		detail.clear()
		counts.clear()
		layer_order.clear()
		total = 0
		unfiltered_total = -1
		filters = {}
		selected_key = ""
		progress = -1.0
		page = 0
		next_cursor = ""
		_history = [""]
		_signature = signature
		profile_id = id
	_blocked = new_blocked
	if not available() or _blocked:
		note = "Save the profile and select it to inspect records."


## `fresh` (user pressed Refresh): ask the service to re-fingerprint the chain (protocol 1.13); older services never see it.
func refresh(fresh: bool = false) -> void:
	if not available() or _blocked or pending:
		return
	page = 0
	_history = [""]
	_start_index("", fresh)


## Applies new filters (already debounced by the caller). A running request is cancelled first.
func set_filters(wanted: Dictionary) -> void:
	var clean: Dictionary = normalise_filters(wanted)
	if clean == filters:
		return
	filters = clean
	_filter_changed = true
	page = 0
	_history = [""]
	if available() and not _blocked:
		_start_index("")


func clear_filters() -> void:
	set_filters({})


func filters_active() -> bool:
	return not filters.is_empty()


## "N of M objects" while filtered, "N objects" otherwise; empty before the first page.
func matches_text() -> String:
	if unfiltered_total < 0 and rows.is_empty() and total <= 0:
		return ""
	if filters_active() and unfiltered_total >= 0:
		return "%s of %s objects" % [CountText.grouped(total), CountText.grouped(unfiltered_total)]
	return "%s objects" % CountText.grouped(total)


func next_page() -> void:
	if pending or next_cursor.is_empty() or _blocked:
		return
	_history.resize(page + 1)
	_history.append(next_cursor)
	page += 1
	_start_index(_history[page])


func previous_page() -> void:
	if pending or page == 0 or _blocked:
		return
	page -= 1
	_start_index(_history[page])


func select_record(row: Dictionary) -> void:
	if _blocked or pending or not available():
		return
	var key: String = row_key(row)
	if key == selected_key and (not detail.is_empty() or _detail_request >= 0 or not _queued_select.is_empty()):
		return
	selected_key = key
	detail.clear()
	_queued_select = row
	_drain()
	changed.emit()


func cancel() -> void:
	if _index_request >= 0 and not _cancel_sent:
		_send_cancel()
		note = "Cancelling record index..."
		changed.emit()


## The service's per-object problem (protocol 1.11 `diagnostic`: {code, message}); empty when the object is fine.
static func diagnostic_of(row: Dictionary) -> Dictionary:
	var value: Variant = row.get("diagnostic")
	return ManagerState.object(value)


## Rows of the shown page that carry a diagnostic.
func flagged_rows() -> Array[Dictionary]:
	var flagged: Array[Dictionary] = []
	for row: Dictionary in rows:
		if not diagnostic_of(row).is_empty():
			flagged.append(row)
	return flagged


static func row_key(row: Dictionary) -> String:
	return "%s|%s" % [str(row.get("id", "")), str(row.get("category", ""))]


## Drops empty and false entries; strings are trimmed.
static func normalise_filters(wanted: Dictionary) -> Dictionary:
	var clean: Dictionary = {}
	for key: String in ["object", "tag", "changed_by_layer"]:
		var text: String = str(wanted.get(key, "")).strip_edges()
		if not text.is_empty():
			clean[key] = text
	for key: String in ["several_mods_same_tag", "dropped"]:
		if wanted.get(key) == true:
			clean[key] = true
	return clean


func _send_cancel() -> void:
	if _index_request > 0 and not _cancel_sent and client.has_capability("records.cancel"):
		_cancel_sent = true
		client.request("records.cancel", {"request": _index_request})


## The service runs one records request at a time (EAWR-MODS-SVC-0010), so a new query waits for the
## running one (cancelled when it is an index build) and `_drain` sends it once that one has settled.
func _start_index(cursor: String, fresh: bool = false) -> void:
	if not available() or _blocked:
		return
	_queued_index = true
	_queued_cursor = cursor
	_queued_fresh = fresh
	pending = true
	progress = 0.0
	rows.clear()
	note = "Building record index..."
	if _index_request >= 0:
		_discard_index = true
		_send_cancel()
	_drain()
	changed.emit()


func _drain() -> void:
	if _index_request >= 0 or _detail_request >= 0:
		return
	if _queued_index:
		_queued_index = false
		var params: Dictionary = {"profile": profile_id, "limit": PAGE_SIZE, "cursor": null}
		if not _queued_cursor.is_empty():
			params["cursor"] = _queued_cursor
		if not filters.is_empty():
			params["filters"] = filters.duplicate()
		if _queued_fresh and _supports_fresh():
			params["fresh"] = true
		_cancel_sent = false
		_index_request = client.request("records.index", params, -1)
		if _index_request < 0:
			pending = false
			progress = -1.0
			note = "Could not request records."
	elif not _queued_select.is_empty():
		var row: Dictionary = _queued_select
		_queued_select = {}
		_detail_row = row
		_detail_slices = {}
		_slice_count = 0
		_detail_request = _request_detail(0)
		note = "Loading record..." if _detail_request >= 0 else "Could not request record."


## Profile change or disconnect: running work is cancelled and its answer ignored.
func _abandon_requests() -> void:
	_queued_index = false
	_queued_select = {}
	if _index_request >= 0:
		_discard_index = true
		_send_cancel()
	if _detail_request >= 0:
		_discard_detail = true


func _supports_fresh() -> bool:
	var protocol: Dictionary = ManagerState.object(client.hello_result.get("protocol"))
	return int(str(protocol.get("major", 0))) == 1 and int(str(protocol.get("minor", 0))) >= 13


func _request_detail(tag_offset: int) -> int:
	var params: Dictionary = {"profile": profile_id, "id": str(_detail_row.get("id", "")), "category": str(_detail_row.get("category", ""))}
	if tag_offset > 0:
		params["tag_offset"] = tag_offset
	return client.request("records.get", params, -1)


## True when the answer is a partial tag list (`truncated`) and the next slice was requested.
func _fetch_next_slice(result: Dictionary) -> bool:
	if result.get("truncated") != true or not (result.get("next_tag_offset") is float or result.get("next_tag_offset") is int):
		return false
	var next_offset: int = int(str(result["next_tag_offset"]))
	# A slice that does not advance would loop forever; show what we have.
	if next_offset <= int(str(result.get("tag_offset", 0))) or next_offset >= int(str(result.get("tag_count", next_offset + 1))):
		return false
	_slice_count += 1
	if _slice_count >= RecordsSlices.MAX_SLICES:
		return false
	var request: int = _request_detail(next_offset)
	if request < 0:
		return false
	_detail_request = request
	var tags: Array[Dictionary] = ManagerState.rows(_detail_slices.get("tags"))
	tags.append_array(ManagerState.rows(result.get("tags")))
	_detail_slices = result.duplicate()
	_detail_slices["tags"] = tags
	note = "Loading record tags: %d / %s" % [tags.size(), CountText.whole(result["tag_count"]) if result.has("tag_count") else "?"]
	return true


## Completes a sliced answer: all tags in one list, no paging members.
func _finish_slices(result: Dictionary) -> Dictionary:
	if _detail_slices.is_empty():
		return result
	var merged: Dictionary = RecordsSlices.merge(_detail_slices, result)
	_detail_slices = {}
	return merged


func _event(id: int, name: String, data: Dictionary) -> void:
	if id == _index_request and not _discard_index and name == "records.progress":
		var whole: float = float(str(data.get("total", 0)))
		progress = clampf(float(str(data.get("done", 0))) / whole, 0.0, 1.0) if whole > 0.0 else 0.0
		note = "%s: %s / %s" % [str(data.get("stage", "Building index")), CountText.whole(data.get("done", 0)), CountText.whole(data.get("total", 0))]
		changed.emit()


func _response(id: int, method: String, result: Dictionary) -> void:
	if method == "records.index" and id == _index_request:
		_index_request = -1
		if _discard_index:
			_discard_index = false
			_drain()
			changed.emit()
			return
		_apply_index(result)
	elif method == "records.get" and id == _detail_request:
		_detail_request = -1
		if _discard_detail:
			_discard_detail = false
			_detail_slices = {}
		elif _fetch_next_slice(result):
			changed.emit()
			return
		else:
			detail = _finish_slices(result)
			note = str(result.get("id", "")) + RecordsSlices.note(detail, _slice_count)
		_drain()
		changed.emit()


func _apply_index(result: Dictionary) -> void:
	pending = false
	progress = -1.0
	rows = ManagerState.rows(result.get("rows"))
	total = int(str(result.get("total", 0)))
	if filters.is_empty():
		unfiltered_total = total
	_set_layers(result.get("layers"))
	counts = ManagerState.object(result.get("counts"))
	next_cursor = str(result["next_cursor"]) if result.get("next_cursor") is String else ""
	# Until the unfiltered count is known a filtered total must not be called "indexed".
	note = "Records: %s objects indexed" % CountText.grouped(unfiltered_total) if unfiltered_total >= 0 else "Records: counting…"
	if _history.has(next_cursor):
		# Opaque cursors never repeat; if one does the service is faulty, so say so.
		next_cursor = ""
		note += " — service error: repeated page cursor, paging stopped"
	if _filter_changed:
		_filter_changed = false
		if not selected_key.is_empty() and not _shows_selected():
			selected_key = ""
			detail.clear()
	_drain()
	changed.emit()


func _shows_selected() -> bool:
	for row: Dictionary in rows:
		if row_key(row) == selected_key:
			return true
	return false


func _failed(id: int, method: String, code: String, message: String, _data: Dictionary) -> void:
	if method == "records.index" and id == _index_request:
		_index_request = -1
		if _discard_index:
			_discard_index = false
		else:
			pending = false
			progress = -1.0
			note = "Index cancelled." if code == "EAWR-MODS-SVC-0009" else code + ": " + message
		_drain()
		changed.emit()
	elif method == "records.get" and id == _detail_request:
		_detail_request = -1
		if _discard_detail:
			_discard_detail = false
			_detail_slices = {}
		else:
			if not _detail_slices.is_empty():
				detail = _finish_slices({})
				note = "Only part of the tags loaded." + RecordsSlices.note(detail, _slice_count) + " "
			else:
				note = ""
			note += code + ": " + message
		_drain()
		changed.emit()


func _set_layers(value: Variant) -> void:
	var layers: Array[Dictionary] = ManagerState.rows(value)
	layers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(str(a.get("priority", 0))) > int(str(b.get("priority", 0))))
	layer_order.clear()
	for layer: Dictionary in layers:
		layer_order.append(str(layer.get("key", "")))

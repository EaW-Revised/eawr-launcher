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
var _history: Array[String] = [""]
var _index_request: int = -1
var _detail_request: int = -1
var _signature: String = ""
var _blocked: bool = true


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
		cancel()
		_index_request = -1
		_detail_request = -1
		pending = false
		rows.clear()
		detail.clear()
		counts.clear()
		layer_order.clear()
		total = 0
		progress = -1.0
		page = 0
		next_cursor = ""
		_history = [""]
		_signature = signature
		profile_id = id
	_blocked = new_blocked
	if not available() or _blocked:
		note = "Save the profile and select it to inspect records."


func refresh() -> void:
	if not available() or _blocked or pending:
		return
	page = 0
	_history = [""]
	_query("")


func next_page() -> void:
	if pending or next_cursor.is_empty() or _blocked:
		return
	_history.resize(page + 1)
	_history.append(next_cursor)
	page += 1
	_query(_history[page])


func previous_page() -> void:
	if pending or page == 0 or _blocked:
		return
	page -= 1
	_query(_history[page])


func select_record(row: Dictionary) -> void:
	if _blocked or pending or not available():
		return
	detail.clear()
	_detail_request = client.request("records.get", {"profile": profile_id, "id": str(row.get("id", "")), "category": str(row.get("category", ""))}, -1)
	note = "Loading record..." if _detail_request >= 0 else "Could not request record."
	changed.emit()


func cancel() -> void:
	if _index_request > 0 and client.has_capability("records.cancel"):
		client.request("records.cancel", {"request": _index_request})
		note = "Cancelling record index..."
		changed.emit()


func _query(cursor: String) -> void:
	if not available() or _blocked:
		return
	var params: Dictionary = {"profile": profile_id, "limit": PAGE_SIZE, "cursor": null}
	if not cursor.is_empty():
		params["cursor"] = cursor
	_detail_request = -1
	detail.clear()
	rows.clear()
	pending = true
	progress = 0.0
	note = "Building record index..."
	_index_request = client.request("records.index", params, -1)
	if _index_request < 0:
		pending = false
		note = "Could not request records."
	changed.emit()


func _event(id: int, name: String, data: Dictionary) -> void:
	if id == _index_request and name == "records.progress":
		var whole: float = float(str(data.get("total", 0)))
		progress = clampf(float(str(data.get("done", 0))) / whole, 0.0, 1.0) if whole > 0.0 else 0.0
		note = "%s: %s / %s" % [str(data.get("stage", "Building index")), str(data.get("done", 0)), str(data.get("total", 0))]
		changed.emit()


func _response(id: int, method: String, result: Dictionary) -> void:
	if method == "records.index" and id == _index_request:
		_index_request = -1
		pending = false
		progress = -1.0
		rows = ManagerState.rows(result.get("rows"))
		total = int(str(result.get("total", 0)))
		_set_layers(result.get("layers"))
		counts = ManagerState.object(result.get("counts"))
		next_cursor = str(result["next_cursor"]) if result.get("next_cursor") is String else ""
		note = "%s records — page %s" % [str(result.get("total", 0)), page + 1]
		if _history.has(next_cursor):
			# Opaque cursors never repeat; if one does the service is faulty, so say so.
			next_cursor = ""
			note += " — service error: repeated page cursor, paging stopped"
		changed.emit()
	elif method == "records.get" and id == _detail_request:
		_detail_request = -1
		detail = result
		note = str(result.get("id", ""))
		changed.emit()


func _failed(id: int, method: String, code: String, message: String, _data: Dictionary) -> void:
	if (method == "records.index" and id == _index_request) or (method == "records.get" and id == _detail_request):
		_index_request = -1
		_detail_request = -1
		pending = false
		progress = -1.0
		note = "Index cancelled." if code == "EAWR-MODS-SVC-0009" else code + ": " + message
		changed.emit()


func _set_layers(value: Variant) -> void:
	var layers: Array[Dictionary] = ManagerState.rows(value)
	layers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(str(a.get("priority", 0))) > int(str(b.get("priority", 0))))
	layer_order.clear()
	for layer: Dictionary in layers:
		layer_order.append(str(layer.get("key", "")))

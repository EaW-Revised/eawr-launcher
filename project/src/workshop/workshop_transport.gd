class_name WorkshopTransport
extends Node
## Only installed item numbers are posted; no API key, paths, names or descriptions.

signal completed(success: bool, details: Array[Dictionary])
signal collection_completed(success: bool, details: Array[Dictionary])
signal page_completed(id: String, success: bool, html: String)

const ENDPOINT: String = "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/"
const COLLECTION_ENDPOINT: String = "https://api.steampowered.com/ISteamRemoteStorage/GetCollectionDetails/v1/"
var _kind: String = "items"
var _http: HTTPRequest
var _page: HTTPRequest
var _page_id: String = ""
## Pages are read at most one per PAGE_INTERVAL_MS, on top of the lookup's one-at-a-time queue and 7-day cache.
const PAGE_INTERVAL_MS: int = 1000
var _last_page_ms: int = -PAGE_INTERVAL_MS


func request(ids: PackedStringArray) -> void:
	_send(ENDPOINT, _item_fields(ids), "items")


static func _item_fields(ids: PackedStringArray) -> PackedStringArray:
	var fields: PackedStringArray = ["itemcount=" + str(ids.size())]
	for index: int in ids.size():
		fields.append("publishedfileids%5B" + str(index) + "%5D=" + ids[index].uri_encode())
	return fields


func request_collection(id: String) -> void:
	_send(COLLECTION_ENDPOINT, ["collectioncount=1", "publishedfileids%5B0%5D=" + id.uri_encode()], "collection")


func _send(endpoint: String, fields: PackedStringArray, kind: String) -> void:
	_kind = kind
	if _http == null:
		_http = HTTPRequest.new()
		_http.timeout = 8.0
		_http.body_size_limit = 1048576
		add_child(_http)
		_http.request_completed.connect(_finished)
	var error: Error = _http.request(endpoint, ["Content-Type: application/x-www-form-urlencoded"], HTTPClient.METHOD_POST, "&".join(fields))
	if error != OK:
		_deliver(false, ManagerState.rows([]))


## GET of one item's public Workshop page (only the item number is sent), for a title the Web API would not give.
func request_page(id: String) -> void:
	if _page == null:
		_page = HTTPRequest.new()
		_page.timeout = 8.0
		_page.body_size_limit = WorkshopPage.SEARCH_LIMIT
		# Real run 11-30: with Godot's default request headers Steam answered 429; with these it answers 200.
		_page.accept_gzip = false
		add_child(_page)
		_page.request_completed.connect(func(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
			page_completed.emit(_page_id, result == HTTPRequest.RESULT_SUCCESS and status == 200, body.get_string_from_utf8()))
	_page_id = id
	var wait: int = page_wait_ms(_last_page_ms, Time.get_ticks_msec())
	if wait > 0 and is_inside_tree():
		await get_tree().create_timer(wait / 1000.0).timeout
	_last_page_ms = Time.get_ticks_msec()
	if _page_id != id:
		return
	if _page.request(WorkshopPage.url(id), WorkshopPage.HEADERS) != OK:
		page_completed.emit(id, false, "")


## Milliseconds still to wait before the next page request may go out.
static func page_wait_ms(last_ms: int, now_ms: int) -> int:
	return maxi(0, last_ms + PAGE_INTERVAL_MS - now_ms)


func cancel() -> void:
	if _http != null:
		_http.cancel_request()
	if _page != null:
		_page.cancel_request()


func _finished(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var parsed: JSON = JSON.new()
	var error: Error = parsed.parse(body.get_string_from_utf8())
	var response: Dictionary = ManagerState.object(ManagerState.object(parsed.data).get("response")) if error == OK else {}
	var field: String = "collectiondetails" if _kind == "collection" else "publishedfiledetails"
	var valid: bool = error == OK and result == HTTPRequest.RESULT_SUCCESS and status == 200 and response.get(field) is Array
	_deliver(valid, ManagerState.rows(response.get(field)))


func _deliver(success: bool, details: Array[Dictionary]) -> void:
	if _kind == "collection":
		collection_completed.emit(success, details)
	else:
		completed.emit(success, details)

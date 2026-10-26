class_name WorkshopTransport
extends Node
## Only installed item numbers are posted; no API key, paths, names or descriptions.

signal completed(success: bool, details: Array[Dictionary])

const ENDPOINT: String = "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/"
var _http: HTTPRequest


func request(ids: PackedStringArray) -> void:
	if _http == null:
		_http = HTTPRequest.new()
		_http.timeout = 8.0
		_http.body_size_limit = 1048576
		add_child(_http)
		_http.request_completed.connect(_finished)
	var fields: PackedStringArray = ["itemcount=" + str(ids.size())]
	for index: int in ids.size():
		fields.append("publishedfileids%5B%d%5D=%s" % [index, ids[index].uri_encode()])
	var error: Error = _http.request(ENDPOINT, ["Content-Type: application/x-www-form-urlencoded"], HTTPClient.METHOD_POST, "&".join(fields))
	if error != OK:
		completed.emit(false, ManagerState.rows([]))


func cancel() -> void:
	if _http != null:
		_http.cancel_request()


func _finished(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var parsed: JSON = JSON.new()
	var error: Error = parsed.parse(body.get_string_from_utf8())
	var response: Dictionary = ManagerState.object(ManagerState.object(parsed.data).get("response")) if error == OK else {}
	var valid: bool = error == OK and result == HTTPRequest.RESULT_SUCCESS and status == 200 and response.get("publishedfiledetails") is Array
	completed.emit(valid, ManagerState.rows(response.get("publishedfiledetails")))

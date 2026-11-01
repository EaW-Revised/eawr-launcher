class_name UpdateDownload
extends Node
## HTTPS transfers of the updater: small answers into memory, the archive into a file with resume.
## Redirects are followed by hand (at most five, every hop checked against the host allowlist).
## Both calls are coroutines (await them); neither throws, each returns a result dictionary:
##   {"ok": bool, "status": int, "headers": {lower-case name: value}, "body": PackedByteArray, "error": String}

const REDIRECT_CODES: Array[int] = [301, 302, 303, 307, 308]
const CHUNK: int = 1048576

## Tests against the local fake release server turn this on in code; no setting reaches it.
var allow_loopback: bool = false
## Optional "host:port" HTTP(S) proxy from the updates settings.
var proxy: String = ""
var timeout_seconds: float = 30.0

var _active: HTTPRequest = null


func cancel() -> void:
	if _active != null:
		_active.cancel_request()


func get_bytes(url: String, request_headers: PackedStringArray, max_bytes: int) -> Dictionary:
	return await _fetch(url, request_headers, "", max_bytes)


## Downloads `url` to `part_path`, resuming a partial file of an unchanged archive. expected_size and
## expected_sha256 describe the archive from the manifest; a part from another archive is discarded.
func download_archive(url: String, part_path: String, expected_size: int, expected_sha256: String) -> Dictionary:
	var sidecar: String = part_path + ".json"
	var known: Dictionary = UpdateJsonFile.read(sidecar)
	if known.get("sha256") != expected_sha256 or UpdateData.integer(known.get("size", -1)) != expected_size:
		DirAccess.remove_absolute(part_path)
	UpdateJsonFile.write(sidecar, {"sha256": expected_sha256, "size": expected_size})
	var have: int = _size_of(part_path)
	if have > expected_size:
		DirAccess.remove_absolute(part_path)
		have = 0
	if have == expected_size:
		return {"ok": true, "status": 200, "headers": {}, "body": PackedByteArray(), "error": ""}
	var headers: PackedStringArray = PackedStringArray()
	if have > 0:
		headers.append("Range: bytes=%d-" % have)
	var next: String = part_path + ".next"
	DirAccess.remove_absolute(next)
	var answer: Dictionary = await _fetch(url, headers, next, expected_size - have + 1)
	if not answer["ok"] and UpdateData.integer(answer["status"]) != 206:
		DirAccess.remove_absolute(next)
		if UpdateData.integer(answer["status"]) == 416:
			DirAccess.remove_absolute(part_path)
		return answer
	return _merge(answer, part_path, next, have, expected_size)


func _merge(answer: Dictionary, part_path: String, next: String, have: int, expected_size: int) -> Dictionary:
	var status: int = UpdateData.integer(answer["status"])
	var ok: bool = false
	if status == 206 and have > 0:
		var range_text: String = str(UpdateData.dict(answer["headers"]).get("content-range", ""))
		ok = range_text.begins_with("bytes %d-" % have) and range_text.ends_with("/%d" % expected_size) \
			and _append(part_path, next)
	elif status == 200:
		ok = _size_of(next) == expected_size and DirAccess.rename_absolute(next, part_path) == OK
	DirAccess.remove_absolute(next)
	if not ok:
		DirAccess.remove_absolute(part_path)
		answer["ok"] = false
		answer["error"] = "the server answer did not fit the download (it will start again)"
		return answer
	answer["ok"] = _size_of(part_path) == expected_size
	if not answer["ok"]:
		answer["error"] = "the download is incomplete"
	return answer


static func _append(part_path: String, next: String) -> bool:
	var source: FileAccess = FileAccess.open(next, FileAccess.READ)
	var target: FileAccess = FileAccess.open(part_path, FileAccess.READ_WRITE)
	if source == null or target == null:
		return false
	target.seek_end()
	while source.get_position() < source.get_length():
		target.store_buffer(source.get_buffer(CHUNK))
	return true


static func _size_of(path: String) -> int:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return 0
	var size: int = file.get_length()
	file.close()
	return size


func _fetch(first_url: String, request_headers: PackedStringArray, file_path: String, max_bytes: int) -> Dictionary:
	var url: String = first_url
	for hop: int in UpdateRules.MAX_REDIRECTS + 1:
		if not UpdateRules.url_allowed(url, allow_loopback):
			return _fail(0, "the address is not an allowed update host")
		var answer: Dictionary = await _once(url, request_headers, file_path, max_bytes)
		var status: int = UpdateData.integer(answer["status"])
		if not REDIRECT_CODES.has(status):
			return answer
		url = str(UpdateData.dict(answer["headers"]).get("location", ""))
	return _fail(0, "too many redirects")


func _once(url: String, request_headers: PackedStringArray, file_path: String, max_bytes: int) -> Dictionary:
	var http: HTTPRequest = HTTPRequest.new()
	http.max_redirects = 0
	http.timeout = timeout_seconds
	http.body_size_limit = max_bytes
	if not file_path.is_empty():
		http.download_file = file_path
	_apply_proxy(http)
	add_child(http)
	_active = http
	var all_headers: PackedStringArray = request_headers.duplicate()
	all_headers.append("User-Agent: eawr-launcher/" + ServiceProtocol.client_version())
	all_headers.append("Accept-Encoding: identity")
	var started: Error = http.request(url, all_headers)
	if started != OK:
		_active = null
		http.queue_free()
		return _fail(0, "the request could not start")
	var finished: Array = await http.request_completed
	_active = null
	http.queue_free()
	var result: int = UpdateData.integer(finished[0])
	var status: int = UpdateData.integer(finished[1])
	var headers: Dictionary = {}
	for line: String in UpdateData.strings(finished[2]):
		var colon: int = line.find(":")
		if colon > 0:
			headers[line.substr(0, colon).strip_edges().to_lower()] = line.substr(colon + 1).strip_edges()
	var ok: bool = result == HTTPRequest.RESULT_SUCCESS and status >= 200 and status < 300
	var error: String = "" if ok or REDIRECT_CODES.has(status) else _describe(result, status)
	return {"ok": ok, "status": status, "headers": headers, "body": finished[3], "error": error}


func _apply_proxy(http: HTTPRequest) -> void:
	var colon: int = proxy.rfind(":")
	if colon <= 0 or not proxy.substr(colon + 1).is_valid_int():
		return
	http.set_http_proxy(proxy.substr(0, colon), int(proxy.substr(colon + 1)))
	http.set_https_proxy(proxy.substr(0, colon), int(proxy.substr(colon + 1)))


static func _describe(result: int, status: int) -> String:
	if result != HTTPRequest.RESULT_SUCCESS:
		return "network error %d" % result
	return "the server answered %d" % status


static func _fail(status: int, message: String) -> Dictionary:
	return {"ok": false, "status": status, "headers": {}, "body": PackedByteArray(), "error": message}

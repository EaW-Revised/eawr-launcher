class_name UpdateDownload
extends Node
## HTTPS transfers of the updater: small answers into memory, the archive into a file with resume.
## Redirects are followed by hand (at most five, every hop checked against the host allowlist).
## Both calls are coroutines (await them); neither throws, each returns a result dictionary:
##   {"ok": bool, "status": int, "headers": {lower-case name: value}, "body": PackedByteArray, "error": String}

## Emitted while the archive arrives: the share of the expected size that is on disk (0.0 to 1.0).
signal progressed(fraction: float)
signal transfer_started
signal checking_file

## How a whole-file check ended: no match, a match, or stopped by a cancel (nothing may be removed then).
enum Check { NO, YES, STOPPED, UNREADABLE }

const REDIRECT_CODES: Array[int] = [301, 302, 303, 307, 308]
const CHUNK: int = 1048576

## Tests against the local fake release server turn this on in code; no setting reaches it.
var allow_loopback: bool = false
## Optional "host:port" HTTP(S) proxy from the updates settings.
var proxy: String = ""
var timeout_seconds: float = 30.0
## Optional deadline shared by the listing and manifest requests of a startup check.
var deadline_msec: int = 0
## Hashes, the copy fallback and the resume append run on its worker thread (launcher#128).
var file_work: UpdateFileWork = UpdateFileWork.new()

var _cancelled: bool = false
var _have_before: int = 0
var _expected_total: int = 0


func cancel() -> void:
	_cancelled = true


func _is_cancelled() -> bool:
	return _cancelled


## `token` (private channel only) is sent as a bearer header to the first address if it is the token host, and to no
## other address: a redirect to a different origin (the signed download address) never carries it.
func get_bytes(url: String, request_headers: PackedStringArray, max_bytes: int, token: String = "") -> Dictionary:
	_cancelled = false
	return await _fetch(url, request_headers, "", max_bytes, token)


## Downloads `url` to `part_path`, resuming a partial file of an unchanged archive. expected_size and
## expected_sha256 describe the archive from the manifest; a part from another archive is discarded.
## A cancel (while a kept file is hashed or while the archive arrives) returns {"cancelled": true}; the bytes on disk are
## kept for the next try, which the client does not start by itself.
func download_archive(url: String, part_path: String, expected_size: int, expected_sha256: String,
		token: String = "", accept: String = "") -> Dictionary:
	var sidecar: String = part_path + ".json"
	_cancelled = false
	# Recover a complete download before sidecar cleanup or opening another response file.
	for path: String in [part_path, part_path + ".next"]:
		var found: Check = await _verified(path, expected_size, expected_sha256)
		if found == Check.STOPPED:
			return _stopped(_fail(0, ""))
		if found == Check.UNREADABLE:
			return _fail(0, "The saved download could not be read. Please try again.")
		if found == Check.YES:
			return _accepted(path)
	var known: Dictionary = UpdateJsonFile.read(sidecar)
	var next: String = part_path + ".next"
	if known.get("sha256") != expected_sha256 or UpdateData.integer(known.get("size", -1)) != expected_size:
		DirAccess.remove_absolute(part_path)
		DirAccess.remove_absolute(next)
	UpdateJsonFile.write(sidecar, {"sha256": expected_sha256, "size": expected_size})
	if _size_of(part_path) == 0 and _size_of(next) > 0 and _size_of(next) < expected_size:
		# A fresh download whose rename was refused and whose copy a Cancel stopped kept its bytes only as .next
		# (launcher#132): they are the start of this archive, so resume from them instead of deleting them.
		var adopted: Dictionary = await _place(next, part_path)
		if UpdateData.flag(adopted["cancelled"]):
			return _stopped(_fail(0, ""))
		if not UpdateData.flag(adopted["ok"]):
			return _fail(0, "The saved download could not be prepared. Please try again.")
	var have: int = _size_of(part_path)
	if have > expected_size:
		DirAccess.remove_absolute(part_path)
		have = 0
	if have == expected_size:
		DirAccess.remove_absolute(part_path)
		have = 0
	var headers: PackedStringArray = PackedStringArray()
	if not accept.is_empty():
		headers.append("Accept: " + accept)
	if have > 0:
		headers.append("Range: bytes=%d-" % have)
	DirAccess.remove_absolute(next)
	_have_before = have
	_expected_total = expected_size
	transfer_started.emit()
	var answer: Dictionary = await _arrived(await _fetch(url, headers, next, expected_size + 1, token), part_path, have,
		expected_size, expected_sha256)
	# A player Cancel during the transfer ends here, not in the client's retry loop (launcher#132); what arrived is kept.
	return _stopped(answer) if _cancelled and not UpdateData.flag(answer["ok"]) else answer


## Keeps what the transfer brought (see _merge) or, when nothing usable arrived, leaves the partial file as it was.
func _arrived(answer: Dictionary, part_path: String, have: int, expected_size: int, expected_sha256: String) -> Dictionary:
	var next: String = part_path + ".next"
	var status: int = UpdateData.integer(answer["status"])
	if status != 0 and status != 200 and status != 206:
		DirAccess.remove_absolute(next)
		if status == 416:
			DirAccess.remove_absolute(part_path)
		return answer
	answer["resumed"] = have > 0
	if _size_of(next) == 0:
		# Nothing arrived (refused, unreachable, an empty answer): the partial file stays as it was.
		DirAccess.remove_absolute(next)
		return answer
	return await _merge(answer, part_path, next, have, expected_size, expected_sha256)


## Keeps whatever arrived (even from a transfer that broke half way) so the next attempt resumes from it.
## The final SHA-256 check is what proves the bytes (the client restarts once from zero if a resumed file fails
## it); a header that contradicts the request discards them.
func _merge(answer: Dictionary, part_path: String, next: String, have: int, expected_size: int, expected_sha256: String) -> Dictionary:
	var status: int = UpdateData.integer(answer["status"])
	if status == 0:
		# The transfer broke before an answer was reported: treat what arrived as the answer we asked for.
		status = 206 if have > 0 else 200
	var kept: bool = false
	if status == 206 and have > 0:
		var range_text: String = str(UpdateData.dict(answer["headers"]).get("content-range", ""))
		var fits: bool = range_text.is_empty() or (range_text.begins_with("bytes %d-" % have) and range_text.ends_with("/%d" % expected_size))
		if fits and have + _size_of(next) <= expected_size:
			var appended: Dictionary = await file_work.append_file(part_path, next)
			kept = UpdateData.flag(appended.get("ok"))
	elif status == 200:
		if _size_of(next) <= expected_size:
			var placed: Dictionary = await _place(next, part_path)
			kept = UpdateData.flag(placed["ok"])
			if not kept:
				if UpdateData.flag(placed["cancelled"]):
					return _stopped(answer)
				# Even if the destination is locked or the disk is full, verified bytes remain usable. The copy
				# already hashed the response if it read all of it.
				var usable: Check = await _verified(next, expected_size, expected_sha256, str(placed["source_sha256"]))
				if usable == Check.STOPPED:
					return _stopped(answer)
				if usable == Check.YES:
					return _accepted(next)
				answer["ok"] = false
				answer["error"] = placed["error"]
				return answer
	if not kept:
		# A contradictory resume header must not discard a complete, manifest-verified response.
		for path: String in [part_path, next]:
			var found: Check = await _verified(path, expected_size, expected_sha256)
			if found == Check.STOPPED:
				return _stopped(answer)
			if found == Check.UNREADABLE:
				return _fail(0, "The saved download could not be read. Please try again.")
			if found == Check.YES:
				return _accepted(path)
		DirAccess.remove_absolute(next)
		DirAccess.remove_absolute(part_path)
		answer["ok"] = false
		answer["error"] = "the server answer did not fit the download (it will start again)"
		return answer
	DirAccess.remove_absolute(next)
	answer["ok"] = _size_of(part_path) == expected_size
	if not UpdateData.flag(answer["ok"]):
		answer["error"] = "the download is incomplete"
	return answer


## A Windows reader can prevent rename/removal. Keep the source until a copied replacement is verified. The copy and
## its check run off the main thread and hash each file once; "source_sha256" passes the source's hash on.
func _place(source: String, target: String) -> Dictionary:
	var renamed: Error = DirAccess.rename_absolute(source, target)
	if renamed == OK:
		return {"ok": true, "error": "", "cancelled": false, "source_sha256": ""}
	var removed: Error = OK
	if FileAccess.file_exists(target):
		removed = DirAccess.remove_absolute(target)
	var copy: Dictionary = {"copied": removed}
	if removed == OK:
		copy = await file_work.copy_file(source, target, _is_cancelled)
	var verified: bool = UpdateData.flag(copy.get("verified"))
	var message: String = "archive rename failed: Error %d (%s); remove Error %d; copy Error %d; verified %s" % [
		renamed, error_string(renamed), removed, UpdateData.integer(copy.get("copied", OK)), verified]
	print("eawr-updater: " + message)
	if verified:
		DirAccess.remove_absolute(source)
	return {"ok": verified, "error": message, "cancelled": UpdateData.flag(copy.get("cancelled")),
		"source_sha256": str(copy.get("source_sha256", ""))}


## Whether `path` holds the manifest's archive. The hash runs off the main thread (launcher#128); `known` is a hash
## this attempt already took of the same file, so no file is hashed twice. The hash is not shown as download progress.
func _verified(path: String, size: int, sha256: String, known: String = "") -> Check:
	if not FileAccess.file_exists(path):
		return Check.NO
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return Check.UNREADABLE
	var length: int = file.get_length()
	file.close()
	if length != size:
		return Check.NO
	var digest: String = known
	if digest.is_empty():
		checking_file.emit()
		var hashed: Dictionary = await file_work.hash_file(path, _is_cancelled)
		if UpdateData.flag(hashed.get("cancelled")):
			return Check.STOPPED
		digest = str(hashed.get("sha256", ""))
		if digest.is_empty():
			return Check.UNREADABLE
	return Check.YES if not digest.is_empty() and digest == sha256 else Check.NO


## A cancel stopped a file check: report it (the client does not retry it) and leave every file as it was.
static func _stopped(answer: Dictionary) -> Dictionary:
	answer["ok"] = false
	answer["error"] = "the download was cancelled"
	answer["cancelled"] = true
	return answer


static func _accepted(path: String) -> Dictionary:
	return {"ok": true, "status": 200, "headers": {}, "body": PackedByteArray(), "error": "", "path": path}


static func _size_of(path: String) -> int:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return 0
	var size: int = file.get_length()
	file.close()
	return size


func _fetch(first_url: String, request_headers: PackedStringArray, file_path: String, max_bytes: int,
		token: String = "") -> Dictionary:
	var url: String = first_url
	var origin: String = UpdateRules.origin_of(first_url)
	for hop: int in UpdateRules.MAX_REDIRECTS + 1:
		if not UpdateRules.url_allowed(url, allow_loopback):
			return _refuse("the address is not an allowed update host")
		var bearer: String = token if UpdateRules.origin_of(url) == origin and UpdateRules.token_allowed(url, allow_loopback) else ""
		var answer: Dictionary = await _once(url, request_headers, file_path, max_bytes, bearer)
		var status: int = UpdateData.integer(answer["status"])
		if not REDIRECT_CODES.has(status):
			return answer
		url = str(UpdateData.dict(answer["headers"]).get("location", ""))
	return _fail(0, "too many redirects")


func _once(url: String, request_headers: PackedStringArray, file_path: String, max_bytes: int,
		bearer: String = "") -> Dictionary:
	var parts: Dictionary = UpdateRules.split_url(url)
	if parts.is_empty():
		return _refuse("the address is not valid")
	var client: HTTPClient = HTTPClient.new()
	client.read_chunk_size = CHUNK
	_apply_proxy(client)
	var secure: bool = UpdateData.text(parts["scheme"]) == "https"
	var started: Error = client.connect_to_host(UpdateData.text(parts["host"]), UpdateData.integer(parts["port"]),
		TLSOptions.client() if secure else null)
	if started != OK:
		return _fail(0, "the connection could not start")
	if not await _wait_while(client, [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]) \
			or client.get_status() != HTTPClient.STATUS_CONNECTED:
		client.close()
		return _fail(0, "could not connect")
	var all_headers: PackedStringArray = request_headers.duplicate()
	all_headers.append("User-Agent: eawr-launcher/" + ServiceProtocol.client_version())
	all_headers.append("Accept-Encoding: identity")
	all_headers.append("Host: " + UpdateData.text(parts["host"]))
	if not bearer.is_empty():
		all_headers.append("Authorization: Bearer " + bearer)
	if client.request(HTTPClient.METHOD_GET, UpdateData.text(parts["path"]), all_headers) != OK \
			or not await _wait_while(client, [HTTPClient.STATUS_REQUESTING]) or not client.has_response():
		client.close()
		return _fail(0, "no answer")
	var status: int = client.get_response_code()
	var headers: Dictionary = {}
	var received: Dictionary = client.get_response_headers_as_dictionary()
	for name: Variant in received:
		headers[str(name).to_lower()] = str(received[name])
	var body: PackedByteArray = PackedByteArray()
	var complete: bool = await _read_body(client, status, file_path, max_bytes, body)
	client.close()
	var ok: bool = complete and status >= 200 and status < 300
	var error: String = ""
	if not ok and not REDIRECT_CODES.has(status):
		error = "the server answered %d" % status if complete else "the transfer broke off"
	return {"ok": ok, "status": status if complete or status != 0 else 0, "headers": headers, "body": body, "error": error,
		"complete": complete}


## Reads the body into `body`, or appends it to file_path while it arrives (so a broken transfer keeps its part).
## False when the transfer ended early, was cancelled, timed out or went past max_bytes.
func _read_body(client: HTTPClient, status: int, file_path: String, max_bytes: int, body: PackedByteArray) -> bool:
	var file: FileAccess = null
	if not file_path.is_empty() and status >= 200 and status < 300:
		file = FileAccess.open(file_path, FileAccess.WRITE)
		if file == null:
			return false
	var total: int = 0
	var idle_since: int = Time.get_ticks_msec()
	while client.get_status() == HTTPClient.STATUS_BODY:
		if _cancelled or _deadline_passed():
			if file != null:
				file.close()
			return false
		client.poll()
		var chunk: PackedByteArray = client.read_response_body_chunk()
		if chunk.size() > 0:
			idle_since = Time.get_ticks_msec()
			total += chunk.size()
			if file != null and _expected_total > 0:
				progressed.emit(clampf(float(_have_before + total) / float(_expected_total), 0.0, 1.0))
			if total > max_bytes:
				if file != null:
					file.close()
				return false
			if file != null:
				file.store_buffer(chunk)
				file.flush()
				if file.get_error() != OK:
					file.close()
					return false
			elif file_path.is_empty():
				body.append_array(chunk)
		else:
			if _cancelled or float(Time.get_ticks_msec() - idle_since) > timeout_seconds * 1000.0:
				if file != null:
					file.close()
				return false
			await get_tree().process_frame
	if file != null:
		file.close()
	return client.get_status() == HTTPClient.STATUS_CONNECTED or client.get_status() == HTTPClient.STATUS_DISCONNECTED


func _wait_while(client: HTTPClient, states: Array[int]) -> bool:
	var started: int = Time.get_ticks_msec()
	while states.has(client.get_status()):
		client.poll()
		if _cancelled or _deadline_passed() or float(Time.get_ticks_msec() - started) > timeout_seconds * 1000.0:
			return false
		await get_tree().process_frame
	return true


func _deadline_passed() -> bool:
	return deadline_msec > 0 and Time.get_ticks_msec() >= deadline_msec


func _apply_proxy(client: HTTPClient) -> void:
	var colon: int = proxy.rfind(":")
	if colon <= 0 or not proxy.substr(colon + 1).is_valid_int():
		return
	client.set_http_proxy(proxy.substr(0, colon), int(proxy.substr(colon + 1)))
	client.set_https_proxy(proxy.substr(0, colon), int(proxy.substr(colon + 1)))


## A policy refusal (host not allowed, bad address): never retried.
static func _refuse(message: String) -> Dictionary:
	var answer: Dictionary = _fail(0, message)
	answer["refused"] = true
	return answer


static func _fail(status: int, message: String) -> Dictionary:
	return {"ok": false, "status": status, "headers": {}, "body": PackedByteArray(), "error": message}

class_name CopySource
extends RefCounted
## The mods service's copies of a file (eawr-mods-protocol 1.18: copy.list, copy.read, copy.strings, patch.copy) and the
## submods' patch files (1.20: patches.list, patches.draft, patches.save).
## Every call answers `done.call(value, error_code, message)` once; `error_code` is "" on success.

const CHUNK: int = 524288
const STRINGS_PAGE: int = 5000
## Nothing larger is pulled over the pipe into the launcher.
const MAX_BYTES: int = 268435456
const MOUNT_TIMEOUT: int = 600000

var client: ModsServiceClient

var _waiting: Dictionary = {}


func _init(service: ModsServiceClient) -> void:
	client = service
	client.response_received.connect(_response)
	client.request_failed.connect(_failed)


func available() -> bool:
	return client.has_capability("copy.list")


## value: {path, copies: [{copy_id, row, layer, archive, size, sha256, state, reason, cause}]}.
func list(profile: String, path: String, done: Callable) -> void:
	_call("copy.list", {"profile": profile, "path": path}, done)


## value: the copy's bytes. With `first_only` just the first chunk (to see what kind of file it is).
func read(profile: String, copy_id: String, done: Callable, first_only: bool = false) -> void:
	_read_from(profile, copy_id, PackedByteArray(), done, first_only)


## value: every [key, text] row of a .dat string table, as the game reads it.
func strings(profile: String, copy_id: String, done: Callable) -> void:
	_strings_from(profile, copy_id, null, [], done)


## value: the patch.copy result. The copy itself has no deadline: giving up would not stop the service writing.
func patch(profile: String, copy_ids: PackedStringArray, dry_run: bool, done: Callable) -> void:
	_call("patch.copy", {"profile": profile, "copy_ids": Array(copy_ids), "dry_run": dry_run}, done, 120000 if dry_run else -1)


## Submod patch files (1.20). Both reads mount the whole load order, so they may take a while on a cold disk.
func has_patch_files() -> bool:
	return client.has_capability("patches.list") and client.has_capability("patches.draft") and client.has_capability("patches.save")


## value: {features: [{name, layer, state, problem, files, notes}], unfit, left_out}.
func features(profile: String, done: Callable) -> void:
	_call("patches.list", {"profile": profile}, done, MOUNT_TIMEOUT)


## value: {text, problem, changes, base_layer, notes}; one of text and problem is null.
func draft_patch(profile: String, layer: String, path: String, done: Callable) -> void:
	_call("patches.draft", {"profile": profile, "layer": layer, "path": path}, done, MOUNT_TIMEOUT)


## value: {file, kept_copy}. No deadline: giving up would not stop the service writing.
func save_patch(profile: String, layer: String, path: String, patch_name: String, text: String, done: Callable) -> void:
	_call("patches.save", {"profile": profile, "layer": layer, "path": path, "name": patch_name, "text": text}, done, -1)


## An array member of an answer, or an empty one.
static func list_of(value: Variant) -> Array:
	return value if value is Array else []


func _read_from(profile: String, copy_id: String, so_far: PackedByteArray, done: Callable, first_only: bool) -> void:
	var params: Dictionary = {"profile": profile, "copy_id": copy_id, "offset": so_far.size(), "length": CHUNK}
	_call("copy.read", params, func(value: Dictionary, code: String, message: String) -> void:
		if not code.is_empty():
			done.call(PackedByteArray(), code, message)
			return
		var piece: PackedByteArray = Marshalls.base64_to_raw(str(value.get("data", "")))
		var total: int = int(str(value.get("total", 0)))
		var bytes: PackedByteArray = so_far
		bytes.append_array(piece)
		if total > MAX_BYTES:
			done.call(PackedByteArray(), ServiceProtocol.ERR_REQUEST_TOO_LARGE, "The file is too large to open here.")
		elif first_only or piece.is_empty() or bytes.size() >= total:
			done.call(bytes, "", "")
		else:
			_read_from(profile, copy_id, bytes, done, first_only))


func _strings_from(profile: String, copy_id: String, cursor: Variant, rows: Array, done: Callable) -> void:
	var params: Dictionary = {"profile": profile, "copy_id": copy_id, "limit": STRINGS_PAGE, "cursor": cursor}
	_call("copy.strings", params, func(value: Dictionary, code: String, message: String) -> void:
		if not code.is_empty():
			done.call([], code, message)
			return
		var page: Variant = value.get("rows", [])
		if page is Array:
			var more: Array = page
			rows.append_array(more)
		if value.get("next_cursor") != null:
			_strings_from(profile, copy_id, value["next_cursor"], rows, done)
		else:
			done.call(rows, "", ""))


func _call(method: String, params: Dictionary, done: Callable, timeout: int = 120000) -> void:
	var id: int = client.request(method, params, timeout)
	if id < 0:
		done.call({}, ServiceProtocol.ERR_TRANSPORT_CLOSED, "The mods service is not connected.")
		return
	_waiting[id] = done


func _response(id: int, _method: String, result: Dictionary) -> void:
	if not _waiting.has(id):
		return
	var done: Callable = _waiting[id]
	_waiting.erase(id)
	done.call(result, "", "")


func _failed(id: int, _method: String, code: String, message: String, _data: Dictionary) -> void:
	if not _waiting.has(id):
		return
	var done: Callable = _waiting[id]
	_waiting.erase(id)
	done.call({}, code, message)

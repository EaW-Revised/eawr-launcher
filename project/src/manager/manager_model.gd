class_name ManagerModel
extends RefCounted
## Presentation state over finished service rows. No discovery or dependency resolution here.

signal changed()
signal play_requested(profile: Dictionary, game_root: String)

var client: ModsServiceClient
var game: Dictionary = {}
var records: Array[Dictionary] = []
var profiles: Array[Dictionary] = []
var selected: Dictionary = {}
var selected_status: String = "unknown"
var layer_rows: Array[Dictionary] = []
var banner: String = ""
var first_run: bool = false
var busy: bool = false
var loaded: bool = false
## Deterministic ids for transcript tests; production uses random ids independent of names.
var profile_id_factory: Callable = Callable()
var _requests: Dictionary = {}
var _creation_queue: Array[Dictionary] = []
var _play_after_save: bool = false
var _preferred_id: String = ""
var _skipped: bool = false


func _init(service: ModsServiceClient) -> void:
	client = service
	client.response_received.connect(_response)
	client.request_failed.connect(_failed)
	client.service_reported.connect(_reported)


func begin(hint: String = "") -> void:
	banner = ""
	busy = true
	loaded = false
	_send("game.find", {} if hint.is_empty() else {"hint": hint})


func refresh() -> void:
	if busy:
		return
	banner = ""
	busy = true
	records.clear()
	_send("mods.discover")
	changed.emit()


func suggestions() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for record: Dictionary in records:
		if str(record.get("role")) == "playable":
			items.append({"name": str(record.get("alias", "")) if record.get("alias") != null
				else str(record.get("name", "")), "leaf": str(record.get("key", ""))})
	items.append({"name": "Unmodded FoC", "leaf": ""})
	return items


func skip() -> void:
	_skipped = true
	first_run = false
	changed.emit()


func create(items: Array[Dictionary]) -> void:
	if busy or items.is_empty():
		return
	banner = ""
	busy = true
	_creation_queue = items.duplicate(true)
	_create_next()
	changed.emit()


func select_profile(id: String) -> void:
	if busy:
		return
	banner = ""
	_preferred_id = id
	busy = true
	selected = {}
	selected_status = "unknown"
	layer_rows.clear()
	_send("profile.load", {"id": id})
	changed.emit()


func copy_profile(name: String) -> void:
	if busy or selected.is_empty():
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["id"] = _new_id()
	copy["name"] = name
	_save(copy)


func rename_profile(name: String) -> void:
	if busy or selected.is_empty() or name.strip_edges().is_empty():
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["name"] = name.strip_edges()
	_save(copy)


func delete_profile() -> void:
	if busy or selected.is_empty():
		return
	banner = ""
	busy = true
	_send("profile.delete", {"id": str(selected.get("id", ""))})
	changed.emit()


func save_launch(mode: String, render_thread: String, fps: int, play: bool = false) -> void:
	if busy or selected.is_empty():
		return
	if play and not can_play():
		show_error("This profile cannot play until the game and all its layers are available.")
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["launch"] = {"mode": mode, "render_thread": render_thread, "frame_rate_limit": fps}
	_play_after_save = play
	_save(copy)


func can_play() -> bool:
	return client.state == ModsServiceClient.State.READY and loaded and not busy \
		and not selected.is_empty() and not game_root().is_empty() \
		and selected_status == "ok"


func game_root() -> String:
	var root: Variant = game.get("root")
	return root if root is String else ""


func _reported(code: String, message: String) -> void:
	show_error("%s: %s" % [code, message])


func show_error(message: String) -> void:
	banner = message
	changed.emit()


func _save(profile: Dictionary) -> void:
	banner = ""
	busy = true
	_send("profile.save", {"profile": profile})
	changed.emit()


func _send(method: String, params: Dictionary = {}) -> void:
	if not client.has_capability(method):
		_failed(-1, method, "Unavailable", "This EAWR service does not support %s yet." % method)
		return
	var id: int = client.request(method, params)
	if id > 0:
		_requests[id] = params
	else:
		_failed(id, method, client.error_code, client.error_message)


func _response(id: int, method: String, result: Dictionary) -> void:
	var params: Dictionary = object(_requests.get(id))
	_requests.erase(id)
	match method:
		"game.find":
			game = result
			records.clear()
			_send("mods.discover")
		"mods.discover":
			records.append_array(rows(result.get("records")))
			if result.get("next_cursor") != null:
				_send(method, {"cursor": str(result["next_cursor"])})
			else:
				profiles.clear()
				_send("profile.list")
		"profile.list":
			profiles.append_array(rows(result.get("profiles")))
			if result.get("next_cursor") != null:
				_send(method, {"cursor": str(result["next_cursor"])})
			else:
				loaded = true
				busy = false
				first_run = profiles.is_empty() and not _skipped
				if not profiles.is_empty():
					var pick: String = str(profiles[0].get("id", ""))
					for profile: Dictionary in profiles:
						if str(profile.get("id", "")) == _preferred_id:
							pick = _preferred_id
					select_profile(pick)
		"profile.load":
			selected = object(result.get("profile"))
			selected_status = str(result.get("status", "unknown"))
			layer_rows = rows(result.get("rows"))
			busy = false
		"chain.resolve":
			var item: Dictionary = _creation_queue[0]
			var profile: Dictionary = _blank_profile(str(item.get("name", "")))
			# The service returns the complete leaf-first chain. Preserve it exactly.
			profile["layers"] = rows(result.get("layers"))
			_send("profile.save", {"profile": profile})
		"profile.save":
			selected = object(result.get("profile"))
			_preferred_id = str(selected.get("id", ""))
			if _play_after_save:
				_play_after_save = false
				busy = false
				play_requested.emit(selected, game_root())
			elif not _creation_queue.is_empty():
				_creation_queue.pop_front()
				_create_next()
			else:
				profiles.clear()
				_send("profile.list")
		"profile.delete":
			selected = {}
			layer_rows.clear()
			_preferred_id = ""
			profiles.clear()
			_send("profile.list")
	if method == "profile.load" and str(selected.get("id", "")) != str(params.get("id", "")):
		show_error("The service returned a different profile than requested.")
		selected = {}
	changed.emit()


func _create_next() -> void:
	if _creation_queue.is_empty():
		_skipped = true
		profiles.clear()
		_send("profile.list")
		return
	var item: Dictionary = _creation_queue[0]
	var leaf: String = str(item.get("leaf", ""))
	if leaf.is_empty():
		_send("profile.save", {"profile": _blank_profile(str(item.get("name", "Unmodded FoC")))})
	else:
		var hints: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/known-chains.json"))
		_send("chain.resolve", {"leaf": leaf, "known_chains": object(hints), "edges": []})


func _failed(id: int, method: String, code: String, message: String) -> void:
	_requests.erase(id)
	busy = false
	_creation_queue.clear()
	_play_after_save = false
	show_error("%s — %s: %s" % [method, code, message])


func _new_id() -> String:
	if profile_id_factory.is_valid():
		var id: String = profile_id_factory.call()
		return id
	return "profile-" + Crypto.new().generate_random_bytes(16).hex_encode()


func _blank_profile(name: String) -> Dictionary:
	return {"format": "eawr-mod-profile", "version": 1, "id": _new_id(), "name": name,
		"layers": [], "order_source": "chain", "separators": [],
		"launch": {"mode": "front-end", "render_thread": "safe", "frame_rate_limit": 120}, "accepted": {}}


static func object(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func rows(value: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if value is Array:
		var array: Array = value
		for item: Variant in array:
			if item is Dictionary:
				result.append(item)
	return result

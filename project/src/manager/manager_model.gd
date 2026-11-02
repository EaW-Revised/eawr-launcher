class_name ManagerModel
extends ManagerState
## Presentation state over finished service rows. No discovery or dependency resolution here.
const LOCKS_REQUEST: Dictionary = {"locks": true}
var _requests: Dictionary = {}
var _creation_queue: Array[Dictionary] = []
var _play_after_save: bool = false
var _preferred_id: String = ""
var _skipped: bool = false
var _batch_saved: int = 0
var _pending_error: String = ""
var _validation_profile: Dictionary = {}
var _save_after_resolve: bool = false
func _init(service: ModsServiceClient, layer_names: LayerNames = null) -> void:
	client = service
	names = layer_names if layer_names != null else LayerNames.new()
	_preferred_id = names.last_launched_profile()
	order_check.labeler = label_for_key
	load_check = LoadCheckModel.new(service)
	load_check.play_blocker = download_note
	workshop_watch = WorkshopWatchModel.new(self)
	load_check.changed.connect(_load_check_changed)
	load_check.finished.connect(_load_check_finished)
	client.response_received.connect(_response)
	client.request_failed.connect(_failed)
	client.service_reported.connect(_reported)
	client.state_changed.connect(_state_changed)
func begin(hint: String = "") -> void:
	banner = ""
	busy = true
	loaded = false
	game_checked = false
	discovery_complete = false
	_send("game.find", {} if hint.is_empty() else {"hint": hint})
func refresh() -> void:
	if busy:
		return
	banner = ""
	busy = true
	discovery_complete = false
	records.clear()
	discovery_warnings.clear()
	_send("mods.discover")
	changed.emit()
func suggestions() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for record: Dictionary in records:
		if str(record.get("role")) == "playable":
			var alias: String = str(record.get("alias", "")) if record.get("alias") is String else ""
			var key: String = str(record.get("key", ""))
			var service_name: String = alias if not alias.is_empty() else str(record.get("name", ""))
			items.append({"name": service_name, "label": names.display(key, service_name), "leaf": key})
	items.append({"name": "Unmodded FoC", "label": "Unmodded FoC", "leaf": ""})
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
	_batch_saved = 0
	_creation_queue = items.duplicate(true)
	_create_next()
	changed.emit()

func select_profile(id: String) -> void:
	if busy:
		return
	banner = ""
	_preferred_id = id
	_play_after_save = false
	busy = true
	selected = {}
	selected_status = "unknown"
	selected_launchable = false
	layer_rows.clear()
	_send("profile.load", {"id": id})
	changed.emit()

func copy_profile(name: String) -> void:
	if busy or selected.is_empty():
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["id"] = _new_id()
	copy["name"] = name
	profile_lists.prepare_copy(selected, str(copy["id"]))
	_save(copy)

func rename_profile(name: String) -> void:
	if busy or selected_locked() or selected.is_empty() or name.strip_edges().is_empty():
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["name"] = name.strip_edges()
	_save(copy)

func delete_profile() -> void:
	if busy or selected_locked() or selected.is_empty():
		return
	banner = ""
	busy = true
	_send("profile.delete", {"id": str(selected.get("id", ""))})
	changed.emit()

func save_launch(mode: String, render_thread: String, fps: int, play: bool = false, use_my_setting: bool = false) -> void:
	if play and not game_profile.is_empty():
		show_error("A game is already starting or running.")
		return
	if busy or selected_locked() or selected.is_empty():
		return
	if play and refuse_download():
		return
	if play and not can_request_play():
		if banner.is_empty():
			show_error("This profile cannot play until the game and all its layers are available.")
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["launch"] = {"mode": mode, "render_thread": render_thread, "frame_rate_limit": null if use_my_setting else fps}
	_play_after_save = false
	if play and order_check.unchecked and names.check_mods_before_playing():
		unchecked_play_requested.emit(copy)
		return
	_play_after_save = play
	_save(copy)

func play_unchecked(profile: Dictionary) -> void:
	if not can_request_play() or not order_check.unchecked or profile.get("id") != selected.get("id") or profile.get("layers") != selected.get("layers"):
		return
	_play_after_save = true
	_save(profile)

func _state_changed(_state: ModsServiceClient.State) -> void:
	changed.emit()

func _reported(code: String, message: String) -> void:
	show_error("%s: %s" % [code, message])

func show_error(message: String) -> void:
	banner = message
	changed.emit()

func _save(profile: Dictionary) -> void:
	profile_lists.prepare_save(profile)
	profile["separators"] = []
	banner = ""
	busy = true
	_validate_profile(profile, true)
	changed.emit()

func save_order(profile: Dictionary) -> void:
	if not busy and not selected_locked() and not selected.is_empty():
		_save(profile)

func accept_order_warnings() -> void:
	if busy or selected_locked() or not order_check.can_accept():
		return
	order_check.accept()
	busy = true
	_validate_profile(_validation_profile, _save_after_resolve)
	changed.emit()

func _validate_profile(profile: Dictionary, save: bool) -> void:
	order_check.unchecked = str(profile.get("order_source")) == "player" and not client.has_capability("chain.check")
	unchecked_profiles[str(profile.get("id", ""))] = order_check.unchecked
	if str(profile.get("order_source")) == "player":
		_validation_profile = profile
		_save_after_resolve = save
		if client.has_capability("chain.check"):
			var params: Dictionary = order_check.params(profile)
			_with_hints("chain.check", params)
		else:
			banner = "Order not checked by this EAWR version."
			selected_launchable = false
			if save:
				_send("profile.save", {"profile": profile})
			else:
				busy = false
		return
	order_check.reset()
	var layers: Array[Dictionary] = rows(profile.get("layers"))
	if layers.is_empty():
		selected_launchable = true
		if save:
			_send("profile.save", {"profile": profile})
		else:
			busy = false
		return
	_validation_profile = profile
	_save_after_resolve = save
	# Do not turn saved order into player edges: those override the service's mod metadata.
	_resolve(str(layers[0]["key"]), [])

func _resolve(leaf: String, edges: Array[Dictionary]) -> void:
	_with_hints("chain.resolve", {"leaf": leaf, "edges": edges})

func _with_hints(method: String, params: Dictionary) -> void:
	var hints: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/known-chains.json"))
	if not hints is Dictionary:
		_failed(-1, method, "Invalid hints", "The shipped known-chain hints could not be read.")
		return
	params["known_chains"] = object(hints)
	_send(method, params)

## Asks which profiles running game instances hold (protocol 1.12). Silent when the service lacks the method.
func refresh_locks() -> void:
	if client.state == ModsServiceClient.State.READY and client.has_capability("profile.locks") and not _requests.values().has(LOCKS_REQUEST):
		var id: int = client.request("profile.locks", {})
		if id > 0:
			_requests[id] = LOCKS_REQUEST

func _apply_locks(result: Dictionary) -> void:
	var locks: Dictionary = {}
	for entry: Dictionary in rows(result.get("locked")):
		locks[str(entry.get("profile", ""))] = entry.get("instances", [])
	var unreadable: Array[int] = []
	if result.get("unreadable") is Array:
		for number: Variant in result["unreadable"]:
			unreadable.append(int(str(number)))
	if locks != service_locks or unreadable != unreadable_instances:
		service_locks = locks
		unreadable_instances = unreadable
		changed.emit()

func _send(method: String, params: Dictionary = {}) -> void:
	if client.state != ModsServiceClient.State.READY:
		_failed(-1, method, "Not connected", "The EAWR service is not connected.")
		return
	if not client.has_capability(method):
		_failed(-1, method, "Unavailable", "This EAWR service does not support %s yet." % method)
		return
	var id: int = client.request(method, params)
	if id > 0:
		_requests[id] = params
	else:
		_failed(id, method, client.error_code, client.error_message)

func _response(id: int, method: String, result: Dictionary) -> void:
	if not _requests.has(id):
		return
	var params: Dictionary = object(_requests.get(id))
	_requests.erase(id)
	if method == "profile.locks":
		_apply_locks(result)
		return
	match method:
		"game.find":
			game = result
			game_checked = true
			records.clear()
			discovery_warnings.clear()
			_send("mods.discover")
		"mods.discover":
			records.append_array(rows(result.get("records")))
			discovery_warnings.append_array(rows(result.get("warnings")))
			if result.get("next_cursor") != null:
				_send(method, {"cursor": str(result["next_cursor"])})
			else:
				discovery_complete = true
				profiles.clear()
				_send("profile.list")
		"profile.list":
			profiles.append_array(rows(result.get("profiles")))
			if result.get("next_cursor") != null:
				_send(method, {"cursor": str(result["next_cursor"])})
			else:
				loaded = true
				busy = false
				refresh_locks()
				first_run = profiles.is_empty() and not _skipped
				if profiles.is_empty():
					load_check.reset()
				if not profiles.is_empty():
					var pick: String = str(profiles[0].get("id", ""))
					for profile: Dictionary in profiles:
						if str(profile.get("id", "")) == _preferred_id:
							pick = _preferred_id
					select_profile(pick)
		"profile.load":
			if str(object(result.get("profile")).get("id", "")) != str(params.get("id", "")):
				_failed(-1, method, "Invalid profile", "The service returned a different profile than requested.")
				return
			selected = object(result.get("profile"))
			selected_status = str(result.get("status", "unknown"))
			layer_rows = rows(result.get("rows"))
			load_check.select_profile(str(selected.get("id", "")))
			_validate_profile(selected, false)
		"chain.check":
			order_check.read(result)
			banner = order_check.note
			selected_launchable = result.get("launchable", false) == true and order_check.diagnostics.is_empty()
			if selected_launchable and _save_after_resolve:
				_save_after_resolve = false
				_send("profile.save", {"profile": _validation_profile})
			else:
				_play_after_save = false
				busy = false
		"chain.resolve":
			selected_launchable = result.get("launchable", false) == true
			if not selected_launchable:
				var diagnostics: PackedStringArray = PackedStringArray()
				for row: Dictionary in rows(result.get("diagnostics")):
					diagnostics.append("%s %s: %s" % [row.get("code", ""), label_for_key(str(row.get("key", ""))), row.get("message", "")])
				_failed(-1, method, "Chain not launchable", "\n".join(diagnostics))
			elif not _creation_queue.is_empty():
				var profile: Dictionary = _new_profile(str(_creation_queue[0].get("name", "")))
				profile["layers"] = rows(result.get("layers"))
				_send("profile.save", {"profile": profile})
			elif _save_after_resolve:
				_save_after_resolve = false
				_send("profile.save", {"profile": _validation_profile})
			else:
				busy = false
		"profile.save":
			profile_lists.saved(object(result.get("profile")))
			selected = object(result.get("profile"))
			_preferred_id = str(selected.get("id", ""))
			if _play_after_save:
				_play_after_save = false
				busy = false
				if refuse_download():
					pass
				elif load_check.available() and names.check_mods_before_playing():
					load_check.prepare_play()
				else:
					play_requested.emit(selected, game_root())
			elif not _creation_queue.is_empty():
				_batch_saved += 1
				_creation_queue.pop_front()
				_create_next()
			else:
				profiles.clear()
				_send("profile.list")
		"profile.delete":
			if profile_lists.state.remove(str(params.get("id", ""))) != OK:
				_pending_error = "Profile deleted; manager list sidecar could not be removed."
			selected = {}
			selected_launchable = false
			layer_rows.clear()
			_preferred_id = ""
			load_check.reset()
			profiles.clear()
			_send("profile.list")
	if not busy and not _pending_error.is_empty():
		banner = _pending_error
		_pending_error = ""
	var list_warning: String = profile_lists.state.take_warning()
	if not list_warning.is_empty():
		banner = list_warning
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
		_send("profile.save", {"profile": _new_profile(str(item.get("name", "Unmodded FoC")))})
	else:
		_resolve(leaf, [])

func _failed(id: int, method: String, code: String, message: String, data: Dictionary = {}) -> void:
	if id > 0 and not _requests.has(id):
		return
	_requests.erase(id)
	if method == "profile.locks":
		return
	if method in ["chain.resolve", "chain.check"]:
		selected_launchable = false
		order_check.reset()
	var error: String = "%s - %s: %s" % [method, code, message]
	if code == ServiceProtocol.SVC_PROFILE_LOCKED:
		error = "%s - %s" % [method, locked_error(message, data)]
		refresh_locks()
	for diagnostic: Dictionary in rows(data.get("diagnostics")):
		error += "\n%s %s: %s" % [diagnostic.get("code", ""), label_for_key(str(diagnostic.get("key", ""))), diagnostic.get("message", "")]
	var recover_batch: bool = not _creation_queue.is_empty() and _batch_saved > 0 \
		and client.state == ModsServiceClient.State.READY and client.has_capability("profile.list")
	_creation_queue.clear()
	_batch_saved = 0
	_play_after_save = false
	_save_after_resolve = false
	_validation_profile = {}
	if recover_batch:
		_pending_error = error
		profiles.clear()
		busy = true
		_send("profile.list")
		return
	busy = false
	if not _pending_error.is_empty():
		error = _pending_error + " | " + error
		_pending_error = ""
	show_error(error)

func _new_id() -> String:
	if profile_id_factory.is_valid():
		var id: String = profile_id_factory.call()
		return id
	return "profile-" + Crypto.new().generate_random_bytes(16).hex_encode()

func _new_profile(name: String) -> Dictionary:
	# Creation intent only. Format, version, launch defaults and acceptance are service-owned.
	return {"id": _new_id(), "name": name, "layers": []}

func _load_check_changed() -> void:
	changed.emit()

func _load_check_finished(launch: bool) -> void:
	if launch and not selected.is_empty() and not refuse_download():
		play_requested.emit(selected, game_root())

func workshop_refreshed(found: Array[Dictionary], warnings: Array[Dictionary], profile_result: Dictionary) -> void:
	if banner == download_note():
		banner = ""
	records = found
	discovery_warnings = warnings
	busy = not selected.is_empty()
	if not selected.is_empty():
		layer_rows = rows(profile_result.get("rows"))
		selected_status = str(profile_result.get("status", "unknown"))
		_validate_profile(selected, false)
	changed.emit()

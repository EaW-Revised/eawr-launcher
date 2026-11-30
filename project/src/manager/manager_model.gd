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
	load_check.check_enabled = check_enabled
	workshop_watch = WorkshopWatchModel.new(self)
	load_check.changed.connect(_load_check_changed)
	load_check.finished.connect(_load_check_finished)
	client.response_received.connect(_response)
	client.request_failed.connect(_failed)
	client.service_reported.connect(_reported)
	client.state_changed.connect(on_state_changed)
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
## Leaves the first-run card and plays the built-in Unmodded FoC.
func skip() -> void:
	_skipped = true
	first_run = false
	if user_profiles().is_empty():
		select_profile(BUILTIN_ID)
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
## First-run "Add from Steam": one new profile whose layers are the picks, top of `layers` = highest priority.
func create_from_picks(name_text: String, layers: Array[Dictionary]) -> void:
	if busy or layers.is_empty() or name_text.strip_edges().is_empty():
		return
	var profile: Dictionary = _new_profile(name_text.strip_edges())
	profile["layers"] = layers.duplicate(true)
	profile["order_source"] = "player"
	_save(profile)
func select_profile(id: String) -> void:
	if busy:
		return
	banner = ""
	if id == BUILTIN_ID:
		_skipped = true
		first_run = false
		for profile: Dictionary in profiles:
			if str(profile.get("id", "")) == BUILTIN_ID and profile.get("builtin") == true:
				_save_builtin()
				return
	_preferred_id = id
	_play_after_save = false
	busy = true
	selected = {}
	selected_status = "unknown"
	selected_launchable = false
	layer_rows.clear()
	_send("profile.load", {"id": id})
	changed.emit()
## The built-in profile is not on disk until first used: the service then fills in its launch defaults.
func _save_builtin() -> void:
	_preferred_id = BUILTIN_ID
	_play_after_save = false
	_save({"id": BUILTIN_ID, "name": BUILTIN_NAME, "layers": []})
func copy_profile(name: String) -> void:
	if busy or selected.is_empty():
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["id"] = _new_id()
	copy["name"] = name
	profile_lists.prepare_copy(selected, str(copy["id"]))
	_save(copy)
func rename_profile(name: String) -> void:
	if busy or selected_is_builtin() or selected_locked() or selected.is_empty() or name.strip_edges().is_empty():
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["name"] = name.strip_edges()
	_save(copy)
func delete_profile() -> void:
	if busy or selected_is_builtin() or selected_locked() or selected.is_empty():
		return
	banner = ""
	busy = true
	_send("profile.delete", {"id": str(selected.get("id", ""))})
	changed.emit()

func save_launch(mode: String, render_thread: String, fps: int, play: bool = false, use_my_setting: bool = false, no_fog: bool = false) -> void:
	if play and instances == null and not game_profile.is_empty():
		show_error("A game is already starting or running.")
		return
	if busy or selected.is_empty():
		return
	if selected_locked():
		if play and can_request_play():
			if order_check.unchecked and names.check_mods_before_playing():
				unchecked_play_requested.emit(selected)
			elif load_check.available() and names.check_mods_before_playing():
				load_check.prepare_play()
			else:
				play_requested.emit(selected, game_root())
		return
	if play and refuse_download():
		return
	if play and not can_request_play():
		if banner.is_empty():
			show_error("This profile cannot play until the game and all its layers are available.")
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["launch"] = LaunchFlags.build(mode, render_thread, null if use_my_setting else fps, no_fog)
	_play_after_save = false
	if play and order_check.unchecked and names.check_mods_before_playing():
		unchecked_play_requested.emit(copy)
		return
	_play_after_save = play
	_save(copy)

func play_unchecked(profile: Dictionary) -> void:
	if not can_request_play() or not order_check.unchecked or profile.get("id") != selected.get("id") or profile.get("layers") != selected.get("layers"):
		return
	if selected_locked():
		play_requested.emit(selected, game_root())
		return
	_play_after_save = true
	_save(profile)
func _reported(code: String, message: String) -> void:
	show_error("%s: %s" % [code, message])
func _save(profile: Dictionary) -> void:
	if str(profile.get("id", "")) == BUILTIN_ID and not rows(profile.get("layers")).is_empty():
		show_error("Unmodded FoC has no mods. Use Profile, New copy… to make a profile you can add mods to.")
		return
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
			locks_requested.emit()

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
		apply_locks(result)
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
				_put_builtin_first()
				var mine: Array[Dictionary] = user_profiles()
				_skipped = _skipped and mine.is_empty() # a skip only holds while no profile of the player's exists
				first_run = mine.is_empty() and not _skipped
				if mine.is_empty():
					load_check.reset()
				var pick: String = ""
				if not mine.is_empty():
					pick = str(mine[0].get("id", ""))
				for profile: Dictionary in profiles:
					if str(profile.get("id", "")) == _preferred_id and (not mine.is_empty() or _skipped):
						pick = _preferred_id
				if not pick.is_empty():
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
			_skipped = false # with no profile left the first-run card comes back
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
## Unmodded FoC leads the list. The service has it once it was used; until then it is an entry made here.
func _put_builtin_first() -> void:
	var entry: Dictionary = {"id": BUILTIN_ID, "name": BUILTIN_NAME, "status": "ok", "builtin": true}
	for index: int in profiles.size():
		if str(profiles[index].get("id", "")) == BUILTIN_ID:
			entry = profiles[index]
			profiles.remove_at(index)
			break
	profiles.push_front(entry)
func _create_next() -> void:
	if _creation_queue.is_empty():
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
		if str(diagnostic.get("message", "")) == message:
			continue # the service repeats its own message as a diagnostic: show it once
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

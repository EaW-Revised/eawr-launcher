class_name ManagerRequests
extends ManagerState
## Service request plumbing under ManagerModel: sending, failures, lock queries, and the order check (chain.check /
## chain.resolve) that runs before a profile is saved. ManagerModel owns the player actions and the reply sequencing.

const LOCKS_REQUEST: Dictionary = {"locks": true}

var _requests: Dictionary = {}


func _reported(code: String, message: String) -> void:
	show_problem(PlayerWords.scrub(message, self), "%s: %s" % [code, message])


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


## Asks the service for the same game again, after a setting it reads has changed. The mods are listed again as well.
func find_game_again() -> void:
	if busy:
		return
	banner = ""
	busy = true
	discovery_complete = false
	_send("game.find", {"hint": game_root()})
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


## Revised is always on: an "off" an earlier launcher saved is written back, also while a game runs (the service
## only writes the settings file).
func keep_revised_on() -> void:
	if not client.has_capability("settings.set_builtin_layer"):
		return
	for row: Dictionary in layer_rows:
		if row.get("key") == "builtin:revised" and row.get("enabled") == false:
			row["enabled"] = true
			_send("settings.set_builtin_layer", {"key": "builtin:revised", "enabled": true})


func _send(method: String, params: Dictionary = {}) -> void:
	if client.state != ModsServiceClient.State.READY:
		_failed(-1, method, "Not connected", "The EAWR service is not connected.")
		# A later action must not replace the cause and next step with this generic line.
		if not service_code.is_empty():
			show_problem(ServiceProblem.bar_text(service_code), service_copy)
		return
	if not client.has_capability(method):
		_failed(-1, method, "Unavailable", "This EAWR service does not support %s yet." % method)
		return
	params = LaunchFlags.outgoing(method, params)
	var id: int = client.request(method, params)
	if id > 0:
		_requests[id] = params
	else:
		_failed(id, method, client.error_code, client.error_message)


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
	if method == "settings.set_builtin_layer": # nothing else waits on it
		show_problem(failure_text(method, code, message, data), failure_copy(method, code, message, data))
		return
	if method in ["chain.resolve", "chain.check"]:
		selected_launchable = false
		order_check.reset()
	var error: String = failure_text(method, code, message, data)
	if code == ServiceProtocol.SVC_PROFILE_LOCKED:
		refresh_locks()
	var recover_batch: bool = not _creation_queue.is_empty() and _batch_saved > 0 \
		and client.state == ModsServiceClient.State.READY and client.has_capability("profile.list")
	_creation_queue.clear()
	_guide_creating = false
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
	var copy: String = failure_copy(method, code, message, data)
	if not _pending_error.is_empty():
		error = _pending_error + " | " + error
		copy = _pending_error + " | " + copy
		_pending_error = ""
	show_problem(error, copy)

class_name ManagerModel
extends ManagerRequests
## Presentation state over finished service rows. No discovery or dependency resolution here; the request
## plumbing and the order check before a save are in ManagerRequests.
func scrub_order_message(text: String) -> String:
	return PlayerWords.scrub(text, self)

func _init(service: ModsServiceClient, layer_names: LayerNames = null) -> void:
	client = service
	names = layer_names if layer_names != null else LayerNames.new()
	_preferred_id = names.last_launched_profile()
	order_check.labeler = label_for_key
	order_check.scrubber = scrub_order_message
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


var game_state_path: String = ""
var _chosen_game_hint: String = ""

func begin(hint: String = "") -> void:
	if hint != _chosen_game_hint:
		_chosen_game_hint = ""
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
	_send("mods.discover", ManualFolders.discover_params(names))
	changed.emit()


func skip() -> void: # leaves the first-run card for the built-in Unmodded FoC
	_skipped = true
	guide_step = 0
	guide_profile_id = ""
	first_run = false
	if user_profiles().is_empty(): select_profile(BUILTIN_ID)
	changed.emit()


func create(items: Array[Dictionary]) -> void:
	if busy or items.is_empty():
		return
	banner = ""
	busy = true
	_guide_creating = first_run and guide_step == 1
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
	if guide_step >= 2 and id != guide_profile_id:
		guide_step = 0
		guide_profile_id = ""
		first_run = false
	banner = ""
	if id == BUILTIN_ID:
		if guide_step <= 1:
			guide_step = 0
			guide_profile_id = ""
			_skipped = true
			first_run = false
		if builtin_unsaved():
			_play_after_save = false
			_preferred_id = BUILTIN_ID # not on disk yet: the first use saves it, the service fills in the launch defaults
			_save({"id": BUILTIN_ID, "name": BUILTIN_NAME, "layers": []})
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

func copy_profile(name: String) -> void:
	if busy or selected.is_empty():
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["id"] = _new_id()
	copy["name"] = name
	copy["_arguments"] = names.launch_arguments(str(selected.get("id", "")))
	profile_lists.prepare_copy(selected, str(copy["id"]))
	_save(copy)


func rename_profile(name: String) -> void:
	if refuse_builtin() or busy or selected_locked() or selected.is_empty() or name.strip_edges().is_empty():
		return
	var copy: Dictionary = selected.duplicate(true)
	copy["name"] = name.strip_edges()
	_save(copy)


func delete_profile() -> void:
	if refuse_builtin() or busy or selected_locked() or selected.is_empty():
		return
	banner = ""
	busy = true
	_send("profile.delete", {"id": str(selected.get("id", ""))})
	changed.emit()


func save_launch(fps: int, play: bool = false, use_my_setting: bool = false, no_fog: bool = false, skip_intros: bool = false, render_driver: String = "", game_files: String = "", arguments: String = "") -> void:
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
			show_error("This profile cannot play until the game and all its mods are available.")
		return
	var copy: Dictionary = selected.duplicate(true).merged({"launch": LaunchFlags.build(null if use_my_setting else fps, no_fog, skip_intros, render_driver, game_files)}, true)
	var parsed: ProfileArguments = ProfileArguments.new(arguments)
	if not parsed.error.is_empty():
		show_error(parsed.error)
		return
	copy["_arguments"] = arguments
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
			if HostPlatform.posix() and not _chosen_game_hint.is_empty() and not game_root().is_empty():
				if not _save_game_root(game_root()):
					_pending_error = "The game folder was found, but could not be saved."
			_chosen_game_hint = ""
			game_checked = true
			records.clear()
			discovery_warnings.clear()
			if client.has_capability("mods.startup"):
				_send("mods.startup", ManualFolders.discover_params(names, {"start": true}))
			else:
				_send("mods.discover", ManualFolders.discover_params(names))
		"mods.discover", "mods.startup":
			records.append_array(rows(result.get("records")))
			discovery_warnings.append_array(rows(result.get("warnings")))
			if result.get("next_cursor") != null:
				_send(method, ManualFolders.discover_params(names, {"cursor": str(result["next_cursor"])}))
			else:
				discovery_complete = true
				records = ManualFolders.without_doubles(records)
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
				put_builtin_first()
				var mine: Array[Dictionary] = user_profiles()
				_skipped = _skipped and mine.is_empty() # a skip only holds while the player has no profile of their own
				first_run = mine.is_empty() and not _skipped
				if first_run and guide_step == 0:
					guide_step = 1
				elif (mine.is_empty() and guide_step > 1) or (not mine.is_empty() and guide_step == 1):
					guide_step = 0
				first_run = guide_step > 0
				if mine.is_empty():
					load_check.reset()
				var pick: String = profile_to_select(_preferred_id, _skipped)
				if not pick.is_empty():
					select_profile(pick)
		"profile.load":
			if str(object(result.get("profile")).get("id", "")) != str(params.get("id", "")):
				_failed(-1, method, "Invalid profile", "The service returned a different profile than requested.")
				return
			selected = object(result.get("profile"))
			_update_guide_mods()
			selected_status = str(result.get("status", "unknown"))
			layer_rows = rows(result.get("rows"))
			keep_revised_on()
			load_check.select_profile(str(selected.get("id", "")))
			_validate_profile(selected, false)
		"chain.check":
			order_check.read(result)
			banner = order_check.note
			var raw: PackedStringArray = []
			for item: Dictionary in order_check.diagnostics + order_check.warnings:
				raw.append("%s %s: %s" % [item.get("code", ""), item.get("key", ""), item.get("message", "")])
			if not raw.is_empty():
				show_problem(banner, "chain.check\n" + "\n".join(raw))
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
				_failed(-1, method, "", PlayerWords.NOT_LAUNCHABLE, {"diagnostics": rows(result.get("diagnostics"))})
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
			selected = object(result.get("profile"))
			if not profile_lists.saved(selected, names):
				_play_after_save = false
				_pending_error = "The launch arguments could not be saved."
			if _guide_creating:
				guide_profile_id = str(selected.get("id", ""))
				guide_step = 2
			_update_guide_mods()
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
				if _creation_queue.is_empty():
					_guide_creating = false
				_create_next()
			else:
				profiles.clear()
				_send("profile.list")
		"profile.delete":
			if not names.set_launch_arguments(str(params.get("id", "")), ""):
				_pending_error = "The launch arguments could not be removed."
			if profile_lists.state.remove(str(params.get("id", ""))) != OK:
				_pending_error = "Profile deleted, but the launcher could not remove its saved list settings."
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


func _load_check_changed() -> void:
	changed.emit()


func _load_check_finished(launch: bool) -> void:
	if launch and not selected.is_empty() and not refuse_download():
		play_requested.emit(selected, game_root())


func workshop_refreshed(found: Array[Dictionary], warnings: Array[Dictionary], profile_result: Dictionary, profile_rows: Array[Dictionary] = [], update_profiles: bool = false) -> void:
	if banner == download_note():
		banner = ""
	records = ManualFolders.without_doubles(found)
	discovery_warnings = warnings
	if update_profiles:
		profiles = profile_rows
		put_builtin_first()
	busy = not selected.is_empty()
	if not selected.is_empty():
		layer_rows = rows(profile_result.get("rows"))
		selected_status = str(profile_result.get("status", "unknown"))
		_validate_profile(selected, false)
	changed.emit()


func _update_guide_mods() -> void:
	guide_observe(selected)


func guide_observe(profile: Dictionary) -> void:
	if guide_step != 2 or str(profile.get("id", "")) != guide_profile_id:
		return
	for layer: Dictionary in rows(profile.get("layers")):
		var key: String = str(layer.get("key", ""))
		if not key.is_empty() and not key.begins_with("base:") and not key.begins_with("builtin:"):
			guide_step = 3
			return


func guide_next() -> void:
	if guide_step == 2:
		guide_step = 3
	else:
		guide_step = 0
		guide_profile_id = ""
		first_run = false
	changed.emit()


func choose_game_folder(folder: String) -> void:
	if busy or folder.is_empty():
		return
	_chosen_game_hint = folder
	begin(folder)
	changed.emit()


func _save_game_root(root: String) -> bool:
	return SteamPatchFolder.save(game_state_path, "game_root", root)

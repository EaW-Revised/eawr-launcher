extends Control
## Starts the service, manager screens and game launch handoff.
##
## Command-line arguments (before or after "--"):
##   --eawr-mods-service <exe>   path of eawr_mods_service; absent means the "service not found" state
##   --eawr-mods-replay <jsonl>  replay a transcript instead of starting the service (tests, demos)
##   --user-data <folder>       forward this exact user-data folder to the service
##   --quit-after-frames <n>     quit with exit code 0 after n frames (headless smoke test)
##   --quit-after-seconds <n>    quit with exit code 0 after n seconds, printing one idle-stats line for the run

var _client: ModsServiceClient = ModsServiceClient.new()
var _quit_after_frames: int = -1
var _play_hook: ReplayPlayHook = null
var _quit_after_msec: int = -1
var _diagnostics: IdleDiagnostics = null
var _frames: int = 0
var _launch_poll_time: float = 1.0
## Seconds (of launcher polls) between `profile.locks` requests.
const LOCK_POLL_SECONDS: int = 5
var _lock_poll_count: int = 0
var _replaying: bool = false
var _replay_has_manager: bool = true
var _model: ManagerModel = null
var _launcher: GameLauncher = null
var _updates: UpdatesPanel = null
var _header: HeaderController = null
var _instances: InstanceState = null
var _running_panel: RunningPanel = null
var _instance_note: AcceptDialog = null
var _presence: ManagerPresence = null
var _presence_ok: bool = false
var _cleanup_dialog: ConfirmationDialog = null
var _stale_dialog: ConfirmationDialog = null
var _mod_notice: ModNotice = null
var _queued_profile: Dictionary = {}
var _queued_root: String = ""
var _idle: IdleGovernor = IdleGovernor.new()
var _watchdog: SessionWatchdog = null
var _session_handoff: bool = false

@onready var _status_label: MiddleLabel = %StatusLabel
@onready var _details_label: Label = %DetailsLabel
@onready var _manager: ManagerScreen = %Manager
func _ready() -> void:
	WindowIcon.install()
	get_window().title = AboutText.title()
	get_window().title_changed.connect(_set_native_title)
	_set_native_title.call_deferred()
	var arguments: Dictionary = LauncherArguments.from_command_line()
	_watchdog = SessionWatchdog.new(arguments)
	_launcher = GameLauncher.new(arguments)
	_model = ManagerModel.new(_client)
	if OS.get_name() == "Linux":
		var data: String = str(arguments.get("--user-data", ""))
		if data.is_empty():
			data = GameWindowPlace.game_folder()
		_model.game_state_path = data.path_join("launcher/launcher.json")
	_launcher.model = _model
	MainWindowGeometry.restore(get_window(), _model.names)
	var action: String = str(arguments.get("--eawr-launch-loop", ""))
	var user_data: String = str(arguments.get("--user-data", ""))
	if user_data.is_empty() and not action.is_empty():
		user_data = action.get_base_dir().get_base_dir()
		var instance_name: String = user_data.get_file()
		if user_data.get_base_dir().get_file() == "instances" and instance_name.is_valid_int() and int(instance_name) >= 2 and int(instance_name) <= 8:
			user_data = user_data.get_base_dir().get_base_dir()
	if not user_data.is_empty():
		arguments["--user-data"] = user_data
		_instances = InstanceState.new(user_data)
		_presence = ManagerPresence.new(user_data)
		_presence_ok = _presence.beat()
		_model.instances = _instances
		_model.locks_requested.connect(_instances.locks_requested)
		_model.locks_updated.connect(_instances.locks_received)
		_running_panel = RunningPanel.new()
		_running_panel.name = "RunningPanel"
		_manager.add_child(_running_panel)
		_running_panel.bind(_model, _watchdog)
		_instance_note = AcceptDialog.new()
		_instance_note.title = "More than one game"
		_instance_note.dialog_text = "Each instance uses its own GPU memory, threads and disk cache."
		add_child(_instance_note)
		_instance_note.confirmed.connect(_play_after_note)
	_manager.bind(_model)
	# Transcript playback is always offline; real manager runs use the asynchronous title adapter.
	if not arguments.has("--eawr-mods-replay"):
		var workshop: WorkshopNamesView = WorkshopNamesView.new()
		add_child(workshop)
		workshop.bind(_model, _manager)
	_add_updates_panel(not arguments.has("--eawr-mods-replay") and UpdateRules.platform_blocker().is_empty())
	_cleanup_dialog = ConfirmationDialog.new()
	_cleanup_dialog.dialog_text = "Remove stopped instance folders? Their settings, logs, replays and caches are deleted. Shared saves and fonts are kept."
	add_child(_cleanup_dialog)
	_cleanup_dialog.confirmed.connect(_clean_instances)
	_header.about_panel().cleanup_requested.connect(func() -> void: _cleanup_dialog.popup_centered())
	_mod_notice = ModNotice.install(self, _model.names, _play)
	_model.play_requested.connect(_play)
	_stale_dialog = ConfirmationDialog.new()
	_stale_dialog.title = "Instance 1 still marked as running"
	_stale_dialog.dialog_text = "Only continue if the instance 1 game is closed. The launcher then stops treating it as running."
	add_child(_stale_dialog)
	_stale_dialog.confirmed.connect(_clear_stale_state)
	_model.clear_stale_requested.connect(func() -> void: _stale_dialog.popup_centered())
	_quit_after_frames = int(str(arguments.get("--quit-after-frames", "-1")))
	_play_hook = ReplayPlayHook.new(arguments)
	var quit_seconds: int = int(str(arguments.get("--quit-after-seconds", "-1")))
	_quit_after_msec = Time.get_ticks_msec() + quit_seconds * 1000 if quit_seconds >= 0 else -1
	_diagnostics = IdleDiagnostics.new(Time.get_ticks_msec(), Engine.get_process_frames(), Engine.get_frames_drawn())
	DimOverlay.install(self)
	get_window().focus_entered.connect(_update_idle)
	_update_idle()
	_client.state_changed.connect(_on_state_changed)
	var replay_path: String = str(arguments.get("--eawr-mods-replay", ""))
	var service_path: String = str(arguments.get("--eawr-mods-service", ""))
	if not replay_path.is_empty():
		_replaying = true
		var replay: ReplayTransport = ReplayTransport.from_file(replay_path)
		_replay_has_manager = replay.has_recorded_method("game.find")
		_client.start(replay)
	elif not service_path.is_empty():
		_client.start(PipeTransport.new(service_path, LauncherArguments.service_arguments(arguments)))
	else:
		_show("service not found", "Service not found",
			"No EAWR mods service was given. Start Revised Launcher from EAWR so it can find the service.")
func _process(delta: float) -> void:
	var wait_usec: int = _idle.wait_usec(Time.get_ticks_usec())
	if wait_usec > 0:
		OS.delay_usec(wait_usec)
	_idle.loop_done(Time.get_ticks_usec())
	_client.poll()
	_launch_poll_time += delta
	if _launcher != null and _model != null and _launch_poll_time >= 1.0:
		_launch_poll_time = 0.0
		_launcher.poll()
		if _presence != null:
			_presence_ok = _presence.beat()
		if _instances != null:
			_scan_instances()
		_lock_poll_count += 1
		if _lock_poll_count >= LOCK_POLL_SECONDS and not _model.busy:
			_lock_poll_count = 0
			_model.refresh_locks()
		_update_idle()
		_refresh_game_state()
	if not _replaying and _model != null:
		# No Workshop polling while a game runs and nobody looks at this window; it resumes on focus.
		_model.workshop_watch.tick(delta, _idle.workshop_watching(get_window().visible, get_window().has_focus()))
	PipeTransport.reap_exited()
	_idle.note_requests(_client.pending_count() > 0)
	var now_msec: int = Time.get_ticks_msec()
	_idle.note_time(now_msec)
	if _diagnostics.due(now_msec):
		print(_diagnostics.sample(now_msec, Engine.get_process_frames(), Engine.get_frames_drawn(), _idle_state()))
	_frames += 1
	if _play_hook.due(_frames): _play(_play_hook.profile(), _play_hook.root)
	if _quit_after_msec >= 0 and now_msec >= _quit_after_msec:
		print(_diagnostics.sample(now_msec, Engine.get_process_frames(), Engine.get_frames_drawn(), _idle_state()))
		_client.shutdown()
		get_tree().quit(0)
	if _quit_after_frames >= 0 and _frames >= _quit_after_frames:
		_client.shutdown()
		get_tree().quit(0)


## Once a second: the pending or running profile (also after a manager restart, issue 20), stale warning, launch errors.
func _refresh_game_state() -> void:
	var locked: String = _launcher.locked_profile()
	var can_clear: bool = false
	var warning: String = ""
	if _instances != null and FileAccess.file_exists(_instances.state_path(1)) and _launcher.pending_profile.is_empty():
		var unverified: bool = _instances.primary_uncertain() or (not _instances.has_row(1) and _instances.locks_verified())
		can_clear = unverified and _launcher.owns_state(_instances.state_path(1))
		if unverified:
			warning = "The launcher cannot tell whether instance 1 is still running. If its game is closed, use Clear stale state before Play."
	if _model.set_game_state(locked, can_clear, warning):
		_model.changed.emit()
	if not _launcher.error_message.is_empty():
		_model.show_error(_launcher.error_message)
		_launcher.error_message = ""
func _input(_event: InputEvent) -> void:
	_idle.note_input(Time.get_ticks_msec())


## What the per-minute idle-stats line reports (issue 64).
func _idle_state() -> Dictionary:
	var window: Window = get_window()
	return {"low_processor": OS.low_processor_usage_mode, "sleep_usec": OS.low_processor_usage_mode_sleep_usec,
		"mode": "unattended" if _idle.is_unattended() else "attended", "requests": _client.pending_methods(),
		"focused": window.has_focus(), "minimized": window.mode == Window.MODE_MINIMIZED}


## A game is starting or running (this window's own, or another instance).
func _game_active() -> bool:
	return _launcher != null and (not _launcher.locked_profile().is_empty() or (_instances != null and _instances.count() > 0))


## Re-chooses the loop rate: slow while a game runs and this window is unfocused or minimized, else normal.
func _update_idle() -> void:
	var window: Window = get_window()
	var minimized: bool = window.mode == Window.MODE_MINIMIZED
	if _idle.update(window.has_focus(), minimized, _game_active(), _client.pending_count() > 0):
		print("eawr-mods: idle mode=%s" % ("unattended" if _idle.is_unattended() else "attended"))
func _scan_instances() -> void:
	var before: Array = [_instances.rows.duplicate(true), _instances.pending.duplicate(true), _instances.primary_pending]
	for id: Variant in _instances.pending.keys():
		if not OS.is_process_running(int(str(id))):
			_instances.pending.erase(id)
	_instances.primary_pending = not _launcher.pending_profile.is_empty()
	_instances.scan(_model.service_locks, _model.unreadable_instances)
	if before != [_instances.rows, _instances.pending, _instances.primary_pending]:
		_model.changed.emit()
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		_set_native_title.call_deferred()
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _model != null:
		MainWindowGeometry.save(get_window(), _model.names)
		# Ask the native loop before Godot teardown: a hung GPU call must not delay tree termination.
		if _watchdog != null and not _session_handoff:
			_watchdog.force_close()
func _exit_tree() -> void:
	if _watchdog != null and not _session_handoff:
		_watchdog.force_close()
	if _model != null and get_window() != null:
		MainWindowGeometry.save(get_window(), _model.names)
	if _presence != null:
		_presence.release()
	_client.shutdown()
	if OS.get_name() == "Linux" and not _session_handoff and _launcher != null:
		_launcher.close_direct_game()
func _on_state_changed(new_state: ModsServiceClient.State) -> void:
	match new_state:
		ModsServiceClient.State.CONNECTING:
			_show("connecting", "Connecting to the EAWR mods service...", "")
		ModsServiceClient.State.READY:
			_show_hello(_client.hello_result)
		ModsServiceClient.State.INCOMPATIBLE:
			_show("incompatible", "This launcher and EAWR do not match", _client.error_message)
		ModsServiceClient.State.FAILED:
			var title: String = "The EAWR mods service could not be used"
			if _client.error_code == ServiceProtocol.ERR_SERVICE_NOT_FOUND:
				title = "Transcript not found" if _replaying else "Service not found"
			_show("error", title, "%s: %s" % [_client.error_code, _client.error_message])
			_model.show_service_down("%s: %s" % [_client.error_code, _client.error_message], UpdateHandover.native_log(_launcher.options))

func _show_hello(result: Dictionary) -> void:
	_updates.set_installed(str(result.get("game_release", "")), _player_root(), UpdateHandover.native_log(_launcher.options))
	_header.show_hello(result)
	_show("ready", "Connected to the EAWR mods service", AboutText.details(result))
	if _replaying and not _replay_has_manager:
		return
	if _client.has_capability("game.find"):
		if not _replaying:
			_model.workshop_watch.prime()
		_model.begin(str(_launcher.options.get("--eawr-game-root", "")))
	else:
		_model.show_error("This EAWR service does not support manager screens yet.")

func _add_updates_panel(startup_checks_allowed: bool) -> void:
	var root: String = ProjectSettings.globalize_path("user://updates")
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(), UpdateStore.new(root), UpdateDownload.new())
	_updates = UpdatesPanel.new(client)
	_updates.startup_checks_allowed = startup_checks_allowed
	_updates.activation_blocker = _update_blocker
	_updates.restart_requested.connect(_restart_into)
	_header = HeaderController.new()
	add_child(_header)
	_header.setup(_updates, self)


## "" when the version may be switched now, else the reason.
func _update_blocker() -> String:
	if not UpdateRules.platform_blocker().is_empty(): return UpdateRules.platform_blocker()
	if _launcher != null and OS.get_name() == "Linux" and not _launcher.locked_profile().is_empty():
		return "Close the game before installing the update."
	if _launcher != null and (not _launcher.pending_profile.is_empty() or (_instances != null and _instances.count() > 0)):
		return "Close the game before installing the update."
	return ""

func _player_root() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()

func _restart_into(version: String) -> void:
	var store: UpdateStore = _updates.client.store
	if _updates.client.linux_image():
		_restart_image()
		return
	var old_root: String = _player_root()
	var new_root: String = store.version_dir(version)
	var godot: String = OS.get_executable_path()
	var old_arguments: PackedStringArray = OS.get_cmdline_args()
	old_arguments.append("--")
	old_arguments.append_array(OS.get_cmdline_user_args())
	var new_arguments: PackedStringArray = UpdateApply.relaunch_arguments(old_arguments, old_root, new_root)
	var new_godot: String = UpdateApply.remap_arguments(PackedStringArray([godot]), old_root, new_root)[0]
	var helper: PackedStringArray = UpdateApply.helper_arguments(store.root, OS.get_process_id(), new_godot, new_arguments, old_arguments)
	var started: bool = false
	if _watchdog != null and _watchdog.configured():
		# Restart through the native launcher so the new session gets native containment again.
		var native_args: PackedStringArray = ["--mods", "--user-data", str(_launcher.options.get("--user-data", "")),
			"--game-root", str(_launcher.options.get("--eawr-game-root", ""))]
		helper = UpdateApply.helper_arguments(store.root, OS.get_process_id(), new_root.path_join(GameLauncher.native_launcher_name()),
			native_args, native_args, old_root.path_join(GameLauncher.native_launcher_name()))
		started = _launcher.handoff_update(godot, UpdateApply.prepare_helper(store.root, helper))
	else:
		started = UpdateApply.start_helper(store.root, godot, helper) > 0
	if not started:
		_updates.show_message("The update could not be started; nothing was changed.")
		return
	_session_handoff = true
	_client.shutdown()
	get_tree().quit(0)


## Linux AppImage: the new image is already in place; the watchdog starts it and restores the old one if it never confirms.
func _restart_image() -> void:
	var image: String = _updates.client.current_image()
	var arguments: PackedStringArray = PackedStringArray()
	if _watchdog != null and _watchdog.configured():
		arguments = ["--mods", "--user-data", str(_launcher.options.get("--user-data", "")),
			"--game-root", str(_launcher.options.get("--eawr-game-root", ""))]
	var command: PackedStringArray = UpdateAppImage.watchdog_arguments(OS.get_process_id(), image, _updates.client.store.root, arguments)
	var started: bool = false
	if _watchdog != null and _watchdog.configured():
		started = _launcher.handoff_update("/bin/sh", command)
	if not started:
		started = OS.create_process("/bin/sh", command, false) > 0
	if not started:
		UpdateAppImage.restore(image)
		_updates.show_message("The update could not be started; the previous version was restored.")
		return
	_session_handoff = true
	_client.shutdown()
	get_tree().quit(0)


func _play(profile: Dictionary, game_root: String) -> void:
	if _model.refuse_download(): return
	if _instances != null:
		_instances.scan(_model.service_locks, _model.unreadable_instances)
		if _instances.primary_uncertain():
			_model.show_error("The launcher cannot tell whether instance 1 is still running. If its game is closed, use Clear stale state before Play.")
			return
		if not _presence_ok and not _presence.other_live():
			_model.show_error("Could not publish this manager window's presence. Try again before playing.")
			return
	if _mod_notice != null and _mod_notice.hold(profile, game_root): return  # issue 118: once per user profile; I understand calls _play again
	if OS.get_name() == "Linux" and (not _launcher.locked_profile().is_empty() or (_instances != null and (_instances.count() > 0 or _presence.other_live()))):
		_model.show_error("A game is already starting or running.")
		return
	if _instances != null and (_instances.count() > 0 or _presence.other_live()):
		if _instances.count() > 0 and not _model.names.instance_note_seen():
			_queued_profile = profile
			_queued_root = game_root
			_instance_note.popup_centered()
			return
		_play_extra(profile, game_root)
		return
	if not _launcher.play(profile, game_root):
		_model.show_error(_launcher.error_message)
		return
	_model.names.remember_launched_profile(str(profile.get("id", "")))
	if _model.guide_step == 3:
		_model.guide_next()
	if not _launcher.should_quit:
		if _instances != null:
			_instances.primary_pending = true
		_model.game_profile = _launcher.locked_profile()
		_model.changed.emit()
	else:
		_session_handoff = true
		_client.shutdown()
		get_tree().quit(0)
func _play_after_note() -> void:
	if _model.refuse_download(_queued_profile): # the queued profile's mods can change while the note is open
		return
	if not _model.names.mark_instance_note_seen():
		_model.show_error("Could not remember the instance notice.")
		return
	_play_extra(_queued_profile, _queued_root)
	_queued_profile = {}
	_queued_root = ""
func _play_extra(profile: Dictionary, game_root: String) -> void:
	if _instances.count() >= _model.names.max_instances():
		_model.show_error("The instance limit has been reached.")
		return
	var pid: int = _launcher.play_instance(profile, _instances.root, game_root)
	if pid <= 0:
		_model.show_error(_launcher.error_message)
		return
	_instances.pending[pid] = {"profile": str(profile.get("id", ""))}
	_model.names.remember_launched_profile(str(profile.get("id", "")))
	if _model.guide_step == 3:
		_model.guide_next()
	_model.changed.emit()

func _clean_instances() -> void:
	var count: int = InstanceCleanup.clean(_instances.root) if _instances != null else 0
	_model.show_error("Cleaned %d stopped instance folder(s)." % count)

func _clear_stale_state() -> void:
	if _instances != null:
		_instances.scan(_model.service_locks, _model.unreadable_instances)
		if not _launcher.owns_state(_instances.state_path(1)) or not _launcher.pending_profile.is_empty() or (_instances.has_row(1) and not _instances.primary_uncertain()):
			_model.show_error("Instance 1 is still running, or another launcher window started it. Nothing was cleared.")
			return
	if not _launcher.clear_stale_state():
		_model.show_error(_launcher.error_message)
		_launcher.error_message = ""
	else:
		_model.set_game_state("", false, "")
		if _instances != null:
			_model.unreadable_instances.erase(1)
			_instances.scan(_model.service_locks, _model.unreadable_instances)
			_model.refresh_locks()
		_model.changed.emit()

func _show(state_word: String, title: String, details: String) -> void:
	_status_label.full_text = title
	_details_label.text = details
	_header.set_connection(state_word, title)
	print("eawr-mods: state=%s %s" % [state_word, details])

func _set_native_title() -> void:
	AboutText.set_native_title(DisplayServer.window_set_title)

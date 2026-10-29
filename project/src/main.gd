extends Control
## Starts the service, manager screens and game launch handoff.
##
## Command-line arguments (before or after "--"):
##   --eawr-mods-service <exe>   path of eawr_mods_service; absent means the "service not found" state
##   --eawr-mods-replay <jsonl>  replay a transcript instead of starting the service (tests, demos)
##   --user-data <folder>       forward this exact user-data folder to the service
##   --quit-after-frames <n>     quit with exit code 0 after n frames (headless smoke test)

const WINDOW_TITLE: String = "EAWR Mods"

var _client: ModsServiceClient = ModsServiceClient.new()
var _quit_after_frames: int = -1
var _frames: int = 0
var _launch_poll_time: float = 1.0
var _replaying: bool = false
var _replay_has_manager: bool = true
var _model: ManagerModel = null
var _launcher: GameLauncher = null

@onready var _status_label: Label = %StatusLabel
@onready var _details_label: Label = %DetailsLabel
@onready var _manager: ManagerScreen = %Manager


func _ready() -> void:
	get_window().title = WINDOW_TITLE
	var arguments: Dictionary = _parse_arguments()
	_launcher = GameLauncher.new(arguments)
	_model = ManagerModel.new(_client)
	_manager.bind(_model)
	# Transcript playback is always offline; real manager runs use the asynchronous title adapter.
	if not arguments.has("--eawr-mods-replay"):
		var workshop: WorkshopNamesView = WorkshopNamesView.new()
		add_child(workshop)
		workshop.bind(_model, _manager)
	_model.play_requested.connect(_play)
	_model.clear_stale_requested.connect(_clear_stale_state)
	_quit_after_frames = int(str(arguments.get("--quit-after-frames", "-1")))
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
			"No EAWR mods service was given. Start EAWR Mods from EAWR so it can find the service.")


func _process(delta: float) -> void:
	_client.poll()
	_launch_poll_time += delta
	if _launcher != null and _model != null and _launch_poll_time >= 1.0:
		_launch_poll_time = 0.0
		_launcher.poll()
		var locked: String = _launcher.locked_profile()
		var can_clear: bool = not _launcher.running_profile.is_empty()
		if _model.game_profile != locked or _model.can_clear_game_state != can_clear:
			_model.game_profile = locked
			_model.can_clear_game_state = can_clear
			_model.changed.emit()
		if not _launcher.error_message.is_empty():
			_model.show_error(_launcher.error_message)
			_launcher.error_message = ""
	if not _replaying and _model != null:
		_model.workshop_watch.tick(delta, get_window().visible or get_window().has_focus())
	PipeTransport.reap_exited()
	_frames += 1
	if _quit_after_frames >= 0 and _frames >= _quit_after_frames:
		_client.shutdown()
		get_tree().quit(0)


func _exit_tree() -> void:
	_client.shutdown()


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
			_model.show_error("%s: %s" % [_client.error_code, _client.error_message])


func _show_hello(result: Dictionary) -> void:
	var protocol_value: Variant = result.get("protocol", {})
	var protocol: Dictionary = protocol_value if protocol_value is Dictionary else {}
	var details: String = "Service %s, engine build %s, game release %s, protocol %s.%s" % [
		str(result.get("service_version", "?")), str(result.get("engine_build", "?")),
		str(result.get("game_release", "?")), str(protocol.get("major", "?")), str(protocol.get("minor", "?"))]
	_show("ready", "Connected to the EAWR mods service", details)
	if _replaying and not _replay_has_manager:
		return
	if _client.has_capability("game.find"):
		if not _replaying:
			_model.workshop_watch.prime()
		_model.begin(str(_launcher.options.get("--eawr-game-root", "")))
	else:
		_model.show_error("This EAWR service does not support manager screens yet.")


func _play(profile: Dictionary, game_root: String) -> void:
	if _model.refuse_download():
		return
	if not _launcher.play(profile, game_root):
		_model.show_error(_launcher.error_message)
		return
	_model.names.remember_launched_profile(str(profile.get("id", "")))
	if not _launcher.should_quit:
		_model.game_profile = _launcher.locked_profile()
		_model.changed.emit()
	else:
		_client.shutdown()
		get_tree().quit(0)


func _clear_stale_state() -> void:
	if not _launcher.clear_stale_state():
		_model.show_error(_launcher.error_message)
		_launcher.error_message = ""
	else:
		_model.game_profile = ""
		_model.can_clear_game_state = false
		_model.changed.emit()


func _show(state_word: String, title: String, details: String) -> void:
	_status_label.text = title
	_details_label.text = details
	print("eawr-mods: state=%s %s" % [state_word, details])


static func _parse_arguments() -> Dictionary:
	var all_arguments: PackedStringArray = OS.get_cmdline_args()
	all_arguments.append_array(OS.get_cmdline_user_args())
	return LauncherArguments.parse(all_arguments)

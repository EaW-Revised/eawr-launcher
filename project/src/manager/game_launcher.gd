class_name GameLauncher
extends RefCounted
## One seam for replacing mod-root with mod-profile when the engine supports profiles.

var options: Dictionary = {}
var error_message: String = ""
var should_quit: bool = false
var pending_profile: String = ""
var running_profile: String = ""
func owns_state(path: String) -> bool:
	var own: String = str(options.get("--eawr-launch-loop-stay-open", "")).replace("\\", "/").simplify_path()
	var requested: String = path.replace("\\", "/").simplify_path()
	if OS.get_name() == "Windows":
		return own.to_lower() == requested.to_lower()
	return own == requested

func clear_stale_state() -> bool:
	var state_path: String = str(options.get("--eawr-launch-loop-stay-open", ""))
	if state_path.is_empty() or not FileAccess.file_exists(state_path) or DirAccess.remove_absolute(state_path) != OK:
		error_message = "Could not clear the running game state."
		return false
	pending_profile = ""
	running_profile = ""
	return true


func poll() -> void:
	var state_path: String = str(options.get("--eawr-launch-loop-stay-open", ""))
	if state_path.is_empty():
		return
	var result_path: String = state_path.get_base_dir().path_join("launch-result.json")
	if not pending_profile.is_empty() and FileAccess.file_exists(result_path):
		var result: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(result_path)))
		if str(result.get("profile", "")) == pending_profile and str(result.get("status", "")) in ["finished", "failed"]:
			if int(str(result.get("exit_code", 0))) == 74:
				error_message = "The game stopped: GPU reset."
			elif str(result["status"]) == "failed":
				error_message = "The game could not be launched (exit code %s)." % str(result.get("exit_code", 0))
			pending_profile = ""
	var state: Dictionary = {}
	if FileAccess.file_exists(state_path):
		var json: JSON = JSON.new()
		if json.parse(FileAccess.get_file_as_string(state_path)) == OK:
			state = ManagerModel.object(json.data)
	running_profile = str(state.get("profile", ""))


func locked_profile() -> String:
	return pending_profile if not pending_profile.is_empty() else running_profile



func _init(arguments: Dictionary = {}) -> void:
	options = arguments


func _current_screen() -> int:
	return DisplayServer.window_get_current_screen()


func _allow_game_foreground() -> void:
	# The native launch loop waits for our request while this manager owns focus.
	# Windows ASFW_ANY lets that loop pass permission to the new game PID.
	# This grants permission only; never activate the manager after Play.
	if OS.get_name() == "Windows":
		DisplayServer.enable_for_stealing_focus(-1)


func _screen_arguments() -> PackedStringArray:
	var screen: int = _current_screen()
	return PackedStringArray(["--eawr-launcher-screen", str(screen)]) if screen >= 0 else PackedStringArray()


func arguments_for(profile: Dictionary, game_root: String) -> PackedStringArray:
	error_message = ""
	var launch: Dictionary = ManagerModel.object(profile.get("launch"))
	if not launch.has("render_thread") or not launch.has("frame_rate_limit"):
		error_message = "The service returned incomplete launch settings for this profile."
		return PackedStringArray()
	var arguments: PackedStringArray = ["--path", str(options.get("--eawr-game-project", "")),
		"--render-thread", str(launch["render_thread"]), "--", "--eawr-front-end",
		"--eawr-game-root", game_root]
	arguments.append_array(_screen_arguments())
	if LaunchFlags.enabled(launch, "no_fog"):
		arguments.append("--eawr-no-fog")  # "Fog of war: off": single player only, the game refuses it in multiplayer
	var roots: PackedStringArray = PackedStringArray()
	for layer: Dictionary in ManagerModel.rows(profile.get("layers")):
		var root: String = str(layer.get("root", ""))
		if root.contains(";"):
			error_message = "Cannot launch this profile directly: a mod folder contains ';'. Use the EAWR profile launcher."
			return PackedStringArray()
		roots.append(root)
	if not roots.is_empty():
		arguments.append_array(["--eawr-mod-root", ";".join(roots)])
	return arguments


func play(profile: Dictionary, game_root: String) -> bool:
	error_message = ""
	should_quit = false
	var next_action: String = str(options.get("--eawr-launch-loop", ""))
	if not next_action.is_empty():
		poll()
		if not locked_profile().is_empty():
			error_message = "A game is already starting or running."
			return false
		return _write_action(next_action, str(profile.get("id", "")))
	var executable: String = str(options.get("--eawr-godot", ""))
	if executable.is_empty() or str(options.get("--eawr-game-project", "")).is_empty():
		error_message = "Start EAWR Mods with a game runtime and game project to play."
		return false
	var arguments: PackedStringArray = arguments_for(profile, game_root)
	if arguments.is_empty():
		return false
	_allow_game_foreground()
	if OS.create_process(executable, arguments, false) < 0:
		error_message = "The game could not be started. Check the runtime and game project."
		return false
	return true


func _write_action(path: String, profile_id: String) -> bool:
	# The caller supplies the launcher's user-data path; no game or mod files are opened.
	var stay_open: bool = not str(options.get("--eawr-launch-loop-stay-open", "")).is_empty()
	if stay_open:
		var result_path: String = str(options["--eawr-launch-loop-stay-open"]).get_base_dir().path_join("launch-result.json")
		if FileAccess.file_exists(result_path) and DirAccess.remove_absolute(result_path) != OK:
			error_message = "Could not clear the previous launch result."
			return false
		pending_profile = profile_id
	var temporary: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		pending_profile = ""
		error_message = "Could not write the launch request."
		return false
	var action: Dictionary = {"action": "launch-profile", "profile": profile_id}
	var screen: int = _current_screen()
	if screen >= 0:
		action["screen"] = screen
	if stay_open:
		action["stay_open"] = true
	file.store_string(JSON.stringify(action))
	file.flush()
	var write_error: Error = file.get_error()
	file.close()
	if write_error == OK:
		_allow_game_foreground()  # before rename makes the request visible to the launch loop
	if write_error != OK or DirAccess.rename_absolute(temporary, path) != OK:
		pending_profile = ""
		error_message = "Could not commit the launch request."
		DirAccess.remove_absolute(temporary)
		return false
	should_quit = not stay_open
	return true


func play_instance(profile_id: String, user_data: String, game_root: String) -> int:
	var service: String = str(options.get("--eawr-mods-service", ""))
	if service.is_empty() or user_data.is_empty():
		error_message = "Cannot locate EAWR to start another instance."
		return -1
	var executable: String = service.get_base_dir().path_join("EAWR.exe")
	_allow_game_foreground()
	var pid: int = OS.create_process(executable, instance_arguments(profile_id, user_data, game_root), false)
	if pid <= 0:
		error_message = "The additional game instance could not be started."
	return pid


func instance_arguments(profile_id: String, user_data: String, game_root: String) -> PackedStringArray:
	var arguments: PackedStringArray = ["--instance", "auto", "--profile", profile_id,
		"--user-data", user_data, "--game-root", game_root, "--"]
	arguments.append_array(_screen_arguments())
	return arguments


func handoff_update(executable: String, arguments: PackedStringArray) -> bool:
	var action: String = str(options.get("--eawr-launch-loop", ""))
	if action.is_empty() or not locked_profile().is_empty() or arguments.is_empty():
		return false
	return UpdateJsonFile.write(action, {"action": "apply-update", "executable": executable, "arguments": Array(arguments)})

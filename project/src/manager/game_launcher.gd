class_name GameLauncher
extends RefCounted
## One seam for replacing mod-root with mod-profile when the engine supports profiles.

var options: Dictionary = {}
var model: ManagerModel = null
var error_message: String = ""
var should_quit: bool = false
const PENDING_FILE: String = "launch-pending.json"
var pending_profile: String = ""
var running_profile: String = ""
## The game process of the last direct start (no launch loop), else 0.
var direct_pid: int = 0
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
	_poll_state()


func _poll_state() -> void:
	var state_path: String = str(options.get("--eawr-launch-loop-stay-open", ""))
	if state_path.is_empty():
		return
	var result_path: String = state_path.get_base_dir().path_join("launch-result.json")
	var pending_path: String = state_path.get_base_dir().path_join(PENDING_FILE)
	if not pending_profile.is_empty() and FileAccess.file_exists(result_path):
		var result: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(result_path)))
		if str(result.get("profile", "")) == pending_profile and str(result.get("status", "")) in ["finished", "failed"]:
			if int(str(result.get("exit_code", 0))) == 74:
				error_message = "The game stopped: GPU reset."
			elif str(result["status"]) == "failed":
				error_message = "The game could not be launched (exit code %s)." % CountText.whole(result.get("exit_code", 0))
			pending_profile = ""
			DirAccess.remove_absolute(pending_path)
	elif not pending_profile.is_empty() and not FileAccess.file_exists(state_path) and _launch_process_gone(pending_path):
		error_message = "The game closed before it finished starting."
		pending_profile = ""
		DirAccess.remove_absolute(pending_path)
	var state: Dictionary = {}
	if FileAccess.file_exists(state_path):
		var json: JSON = JSON.new()
		if json.parse(FileAccess.get_file_as_string(state_path)) == OK:
			state = ManagerModel.object(json.data)
	running_profile = str(state.get("profile", ""))


## True when the launch loop named the game process it started (launch-pending.json: profile + pid) and that process
## has exited. No file or no pid = unknown = keep waiting, so a slow start is never released.
func _launch_process_gone(pending_path: String) -> bool:
	if not FileAccess.file_exists(pending_path):
		return false
	var data: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(pending_path)))
	var pid: int = int(str(data.get("pid", 0)).to_float())  # JSON numbers parse as floats
	return pid > 0 and str(data.get("profile", "")) == pending_profile and not OS.is_process_running(pid)


func locked_profile() -> String:
	return pending_profile if not pending_profile.is_empty() else running_profile



func _init(arguments: Dictionary = {}) -> void:
	options = arguments


func _allow_game_foreground() -> void:
	# The native launch loop waits for our request while this manager owns focus.
	# Windows ASFW_ANY lets that loop pass permission to the new game PID.
	# This grants permission only; never activate the manager after Play.
	if OS.get_name() == "Windows":
		DisplayServer.enable_for_stealing_focus(-1)


func arguments_for(profile: Dictionary, game_root: String) -> PackedStringArray:
	error_message = ""
	var launch: Dictionary = ManagerModel.object(profile.get("launch"))
	if not launch.has("frame_rate_limit"):
		error_message = "The service returned incomplete launch settings for this profile."
		return PackedStringArray()
	# No --render-thread: the game project's own thread model (Separate, the only one it runs) applies.
	var arguments: PackedStringArray = ["--path", str(options.get("--eawr-game-project", "")), "--", "--eawr-front-end",
		"--eawr-game-root", game_root]
	if LaunchFlags.enabled(launch, "no_fog"):
		arguments.append("--eawr-no-fog")  # "Fog of war: off": single player only, the game refuses it in multiplayer
	if LaunchFlags.enabled(launch, "skip_intros"):
		arguments.append("--eawr-skip-intros")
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
	direct_pid = 0
	var next_action: String = str(options.get("--eawr-launch-loop", ""))
	if not next_action.is_empty():
		poll()
		if not locked_profile().is_empty():
			error_message = "A game is already starting or running."
			return false
		return _write_action(next_action, str(profile.get("id", "")))
	var executable: String = str(options.get("--eawr-godot", ""))
	if executable.is_empty() or str(options.get("--eawr-game-project", "")).is_empty():
		error_message = "Start Revised Launcher with a game runtime and game project to play."
		return false
	var arguments: PackedStringArray = arguments_for(profile, game_root)
	if arguments.is_empty():
		return false
	_allow_game_foreground()
	var pid: int = OS.create_process(executable, arguments, false)
	if pid < 0:
		error_message = "The game could not be started. Check the runtime and game project."
		return false
	direct_pid = pid
	return true


func _write_action(path: String, profile_id: String) -> bool:
	# The caller supplies the launcher's user-data path; no game or mod files are opened.
	var stay_open: bool = not str(options.get("--eawr-launch-loop-stay-open", "")).is_empty()
	if stay_open:
		var result_path: String = str(options["--eawr-launch-loop-stay-open"]).get_base_dir().path_join("launch-result.json")
		if FileAccess.file_exists(result_path) and DirAccess.remove_absolute(result_path) != OK:
			error_message = "Could not clear the previous launch result."
			return false
		DirAccess.remove_absolute(result_path.get_base_dir().path_join(PENDING_FILE))
		pending_profile = profile_id
	var temporary: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		pending_profile = ""
		error_message = "Could not write the launch request."
		return false
	var action: Dictionary = {"action": "launch-profile", "profile": profile_id}
	var names_path: String = _write_names(path.get_base_dir())
	if not names_path.is_empty():
		action["mod_names_file"] = names_path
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
	var args: PackedStringArray = instance_arguments(profile_id, user_data, game_root)
	var names_path: String = _write_names(str(options.get("--eawr-launch-loop", "")).get_base_dir())
	if not names_path.is_empty():
		args.append_array(["--eawr-mod-names-file", names_path])
	var pid: int = OS.create_process(executable, args, false)
	if pid <= 0:
		error_message = "The additional game instance could not be started."
	return pid


func _write_names(folder: String) -> String:
	if model == null or folder.is_empty():
		return ""
	var names: Dictionary = {}
	for row: Dictionary in model.layer_rows + model.records:
		var key: String = str(row.get("key", ""))
		if not key.is_empty():
			names[key] = model.layer_name(key)
	var path: String = ProjectSettings.globalize_path(folder.path_join("mod-names-%d.json" % Time.get_ticks_usec()))
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify({"version": 1, "names": names}))
	file.flush()
	var error: Error = file.get_error()
	file.close()
	return path if error == OK else ""


func instance_arguments(profile_id: String, user_data: String, game_root: String) -> PackedStringArray:
	var arguments: PackedStringArray = ["--instance", "auto", "--profile", profile_id,
		"--user-data", user_data, "--game-root", game_root, "--"]
	return arguments


func handoff_update(executable: String, arguments: PackedStringArray) -> bool:
	var action: String = str(options.get("--eawr-launch-loop", ""))
	if action.is_empty() or not locked_profile().is_empty() or arguments.is_empty():
		return false
	return UpdateJsonFile.write(action, {"action": "apply-update", "executable": executable, "arguments": Array(arguments)})

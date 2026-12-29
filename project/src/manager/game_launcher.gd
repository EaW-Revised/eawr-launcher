class_name GameLauncher
extends RefCounted
## One seam for replacing mod-root with mod-profile when the engine supports profiles.

var options: Dictionary = {}
var model: ManagerModel = null
var error_message: String = ""
var should_quit: bool = false
const PENDING_FILE: String = "launch-pending.json"
const MAX_NAMES_BYTES: int = 65536
const NAMES_MAX_AGE: int = 86400
var pending_profile: String = ""
var running_profile: String = ""
## The game process of the last direct start (no launch loop), else 0.
var direct_pid: int = 0
var direct_closing: bool = false
var direct_start_time: String = ""
## Runs the game as the shell's child: ending the shell's process group ends the game and all its children.
const OWNED_GAME: String = 'trap \'sleep 3; /bin/kill -KILL -- -$$\' TERM; "$@" & wait $!; /bin/kill -KILL -- -$$'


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
	if HostPlatform.posix() and direct_pid > 0 and not identity_alive(direct_start_time, _read_process_stat(direct_pid)):
		direct_pid = 0
		direct_closing = false
		direct_start_time = ""
		running_profile = ""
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
	var action: String = str(options.get("--eawr-launch-loop", ""))
	if not action.is_empty():
		_prune_names(action.get_base_dir())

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
	var arguments: PackedStringArray = ["--path", str(options.get("--eawr-game-project", ""))]
	if LaunchFlags.render_driver(launch) == LaunchFlags.D3D12:
		arguments.append_array(["--rendering-driver", LaunchFlags.D3D12])  # an engine argument: before "--", never after it
	arguments.append_array(["--", "--eawr-front-end", "--eawr-game-root", game_root])
	if LaunchFlags.enabled(launch, "no_fog"):
		arguments.append("--eawr-no-fog")  # "Fog of war: off": single player only, the game refuses it in multiplayer
	if LaunchFlags.enabled(launch, "skip_intros"):
		arguments.append("--eawr-skip-intros")
	match LaunchFlags.game_data(launch):
		LaunchFlags.SHARED:
			arguments.append("--eawr-shared-files")
		LaunchFlags.STEAM_PATCH: # only the native launcher knows the Steam install
			error_message = "Cannot launch this profile directly: it uses the Steam game's patch. Use the EAWR profile launcher."
			return PackedStringArray()
	var roots: PackedStringArray = PackedStringArray()
	for layer: Dictionary in ManagerModel.rows(profile.get("layers")):
		var root: String = str(layer.get("root", ""))
		if root.contains(";"):
			error_message = "Cannot launch this profile directly: a mod folder contains ';'. Use the EAWR profile launcher."
			return PackedStringArray()
		roots.append(root)
	if not roots.is_empty():
		arguments.append_array(["--eawr-mod-root", ";".join(roots)])
	var extra: ProfileArguments = ProfileArguments.for_profile(model, str(profile.get("id", "")))
	error_message = extra.error
	if not extra.values.is_empty():
		arguments.append("--eawr-launcher-start")
		arguments.append_array(extra.values)
	return arguments if error_message.is_empty() else PackedStringArray()


func play(profile: Dictionary, game_root: String) -> bool:
	error_message = ""
	should_quit = false
	direct_pid = 0
	direct_closing = false
	direct_start_time = ""
	var next_action: String = str(options.get("--eawr-launch-loop", ""))
	if not next_action.is_empty():
		poll()
		if not locked_profile().is_empty():
			error_message = "A game is already starting or running."
			return false
		return _write_action(next_action, profile)
	var executable: String = str(options.get("--eawr-godot", ""))
	if executable.is_empty() or str(options.get("--eawr-game-project", "")).is_empty():
		error_message = "Start Revised Launcher with a game runtime and game project to play."
		return false
	var arguments: PackedStringArray = arguments_for(profile, game_root)
	if arguments.is_empty():
		return false
	_allow_game_foreground()
	var pid: int
	if HostPlatform.posix():
		# Godot starts every child in a session of its own: the shell leads the game's process group. The setsid program
		# would fork away from the process id Godot returns.
		var grouped: PackedStringArray = ["-c", OWNED_GAME, "eawr-owned", executable]
		grouped.append_array(arguments)
		pid = OS.create_process("/bin/sh", grouped, false)
	else:
		pid = OS.create_process(executable, arguments, false)
	if pid < 0:
		error_message = "The game could not be started. Check the runtime and game project."
		return false
	direct_pid = pid
	if HostPlatform.posix():
		direct_start_time = str(_read_process_stat(pid).get("start_time", ""))
		running_profile = str(profile.get("id", ""))
	return true


func _write_action(path: String, profile: Dictionary) -> bool:
	# The caller supplies the launcher's user-data path; no game or mod files are opened.
	var profile_id: String = str(profile.get("id", ""))
	var extra: ProfileArguments = ProfileArguments.for_profile(model, profile_id)
	if not extra.error.is_empty():
		error_message = extra.error
		return false
	var stay_open: bool = not str(options.get("--eawr-launch-loop-stay-open", "")).is_empty()
	if stay_open:
		var result_path: String = str(options["--eawr-launch-loop-stay-open"]).get_base_dir().path_join("launch-result.json")
		if FileAccess.file_exists(result_path) and DirAccess.remove_absolute(result_path) != OK:
			error_message = "Could not clear the previous launch result."
			return false
		DirAccess.remove_absolute(result_path.get_base_dir().path_join(PENDING_FILE))
		pending_profile = profile_id
	var temporary: String = path + "." + _name_token() + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		pending_profile = ""
		error_message = "Could not write the launch request."
		return false
	var action: Dictionary = {"action": "launch-profile", "profile": profile_id}
	if not extra.values.is_empty():
		action["arguments"] = Array(extra.values)
	var names_path: String = _write_names(path.get_base_dir(), profile)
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
		if not names_path.is_empty():
			DirAccess.remove_absolute(names_path)
		return false
	should_quit = not stay_open
	return true


static func native_launcher_name(platform: String) -> String:
	if platform == HostPlatform.MACOS:
		return "../MacOS/EAWR"  # the service is in the app's Contents/Resources
	return "eawr" if platform == "Linux" else "EAWR.exe"


func play_instance(profile: Dictionary, user_data: String, game_root: String) -> int:
	var service: String = str(options.get("--eawr-mods-service", ""))
	if service.is_empty() or user_data.is_empty():
		error_message = "Cannot locate EAWR to start another instance."
		return -1
	var extra: ProfileArguments = ProfileArguments.for_profile(model, str(profile.get("id", "")))
	if not extra.error.is_empty():
		error_message = extra.error
		return -1
	var executable: String = service.get_base_dir().path_join(native_launcher_name(OS.get_name())).simplify_path()
	_allow_game_foreground()
	var args: PackedStringArray = instance_arguments(str(profile.get("id", "")), user_data, game_root)
	var action: String = str(options.get("--eawr-launch-loop", ""))
	var names_path: String = _write_names(action.get_base_dir(), profile) if not action.is_empty() else ""
	if not names_path.is_empty():
		args.append_array(["--eawr-mod-names-file", names_path])
	args.append_array(extra.values)
	var pid: int = _start_instance(executable, args)
	if pid <= 0:
		if not names_path.is_empty():
			DirAccess.remove_absolute(names_path)
		error_message = "The additional game instance could not be started."
	return pid


func _start_instance(executable: String, args: PackedStringArray) -> int:
	return OS.create_process(executable, args, false)


func _name_token() -> String:
	return "%d-%d-%s" % [OS.get_process_id(), Time.get_ticks_usec(), Crypto.new().generate_random_bytes(8).hex_encode()]


func _prune_names(folder: String, now: int = -1) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	for name: String in DirAccess.get_files_at(folder):
		if not name.begins_with("mod-names-") or not name.ends_with(".json"):
			continue
		var path: String = folder.path_join(name)
		var modified: int = int(FileAccess.get_modified_time(path))
		if modified > 0 and now - modified > NAMES_MAX_AGE and modified == int(FileAccess.get_modified_time(path)):
			DirAccess.remove_absolute(path)
	for name: String in DirAccess.get_directories_at(folder):
		if not name.begins_with("mod-names-") or not name.ends_with(".lock"):
			continue
		var path: String = folder.path_join(name)
		var modified: int = int(FileAccess.get_modified_time(path))
		if modified > 0 and now - modified > NAMES_MAX_AGE and modified == int(FileAccess.get_modified_time(path)):
			DirAccess.remove_absolute(path.path_join("names.tmp"))
			DirAccess.remove_absolute(path)


func _write_names(folder: String, profile: Dictionary) -> String:
	if model == null or folder.is_empty():
		return ""
	var names: Dictionary = {}
	for row: Dictionary in ManagerListState.active_layers(profile):
		var key: String = str(row.get("key", ""))
		if not key.is_empty():
			names[key] = model.layer_name(key)
	var document: String = JSON.stringify({"version": 1, "names": names})
	if document.to_utf8_buffer().size() > MAX_NAMES_BYTES:
		push_warning("Mod names exceed the game handoff limit; launching without them.")
		return ""
	for attempt: int in range(8):
		var stem: String = ProjectSettings.globalize_path(folder.path_join("mod-names-" + _name_token()))
		var path: String = stem + ".json"
		var lock: String = stem + ".lock"
		if DirAccess.make_dir_absolute(lock) != OK:
			continue
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(lock)
			continue
		var temporary: String = lock.path_join("names.tmp")
		var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
		if file == null:
			DirAccess.remove_absolute(lock)
			return ""
		file.store_string(document)
		file.flush()
		var error: Error = file.get_error()
		file.close()
		if error == OK:
			error = DirAccess.rename_absolute(temporary, path)
		DirAccess.remove_absolute(temporary)
		DirAccess.remove_absolute(lock)
		return path if error == OK else ""
	return ""


func instance_arguments(profile_id: String, user_data: String, game_root: String) -> PackedStringArray:
	var arguments: PackedStringArray = ["--instance", "auto", "--profile", profile_id,
		"--user-data", user_data, "--game-root", game_root, "--"]
	return arguments


func handoff_update(executable: String, arguments: PackedStringArray) -> bool:
	var action: String = str(options.get("--eawr-launch-loop", ""))
	if action.is_empty() or not locked_profile().is_empty() or arguments.is_empty():
		return false
	return UpdateJsonFile.write(action, {"action": "apply-update", "executable": executable, "arguments": Array(arguments)})


## End only the process group created for this manager's direct Linux or macOS launch.
func request_direct_game_close() -> bool:
	if not HostPlatform.posix() or not can_request_direct_close(direct_pid, direct_closing) or not _direct_identity_matches():
		return false
	direct_closing = OS.execute("/bin/kill", PackedStringArray(["-TERM", "--", "-%d" % direct_pid])) == 0
	return direct_closing


static func can_request_direct_close(pid: int, closing: bool) -> bool:
	return pid > 0 and not closing


func close_direct_game() -> void:
	if not HostPlatform.posix() or direct_pid <= 0:
		return
	if _direct_identity_matches():
		OS.execute("/bin/kill", PackedStringArray(["-KILL", "--", "-%d" % direct_pid]))
	direct_pid = 0
	direct_closing = false
	direct_start_time = ""
	running_profile = ""


## /proc stat has a parenthesized comm that can contain spaces and parentheses.
static func parse_process_stat(line: String) -> Dictionary:
	var end: int = line.rfind(")")
	if end < 0:
		return {}
	var fields: PackedStringArray = line.substr(end + 1).strip_edges().split(" ", false)
	if fields.size() < 20:
		return {}
	return {"state": fields[0], "pgid": fields[2], "start_time": fields[19]}


static func identity_alive(start_time: String, stat: Dictionary) -> bool:
	return not start_time.is_empty() and str(stat.get("state", "")) not in ["", "Z", "X", "x"] and str(stat.get("start_time", "")) == start_time


static func identity_matches(pid: int, start_time: String, stat: Dictionary) -> bool:
	return pid > 0 and identity_alive(start_time, stat) and str(stat.get("pgid", "")) == str(pid)


## The same answers from `ps -o state=,pgid=,lstart=`: the start time is the rest of the line.
static func parse_ps(line: String) -> Dictionary:
	var fields: PackedStringArray = line.strip_edges().split(" ", false, 2)
	if fields.size() < 3:
		return {}
	return {"state": fields[0].left(1), "pgid": fields[1], "start_time": fields[2].strip_edges()}


static func _read_process_stat(pid: int) -> Dictionary:
	if OS.get_name() == HostPlatform.MACOS:
		var output: Array = []
		var code: int = OS.execute("/bin/ps", PackedStringArray(["-o", "state=,pgid=,lstart=", "-p", str(pid)]), output)
		return parse_ps(str(output[0])) if code == 0 and not output.is_empty() else {}
	var file: FileAccess = FileAccess.open("/proc/%d/stat" % pid, FileAccess.READ)
	if file == null:
		return {}
	var line: String = file.get_line()
	file.close()
	return parse_process_stat(line)


func _direct_identity_matches() -> bool:
	return identity_matches(direct_pid, direct_start_time, _read_process_stat(direct_pid))

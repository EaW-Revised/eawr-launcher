class_name GameLauncher
extends RefCounted
## One seam for replacing mod-root with mod-profile when the engine supports profiles.

var options: Dictionary = {}
var error_message: String = ""
var should_quit: bool = false


func _init(arguments: Dictionary = {}) -> void:
	options = arguments


func arguments_for(profile: Dictionary, game_root: String) -> PackedStringArray:
	error_message = ""
	var launch: Dictionary = ManagerModel.object(profile.get("launch"))
	if not launch.has("render_thread") or not launch.has("frame_rate_limit"):
		error_message = "The service returned incomplete launch settings for this profile."
		return PackedStringArray()
	var arguments: PackedStringArray = ["--path", str(options.get("--eawr-game-project", "")),
		"--render-thread", str(launch["render_thread"]),
		"--max-fps", str(launch["frame_rate_limit"]), "--", "--eawr-front-end",
		"--eawr-game-root", game_root]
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
		return _write_action(next_action, str(profile.get("id", "")))
	var executable: String = str(options.get("--eawr-godot", ""))
	if executable.is_empty() or str(options.get("--eawr-game-project", "")).is_empty():
		error_message = "Start EAWR Mods with a game runtime and game project to play."
		return false
	var arguments: PackedStringArray = arguments_for(profile, game_root)
	if arguments.is_empty():
		return false
	if OS.create_process(executable, arguments, false) < 0:
		error_message = "The game could not be started. Check the runtime and game project."
		return false
	return true


func _write_action(path: String, profile_id: String) -> bool:
	# The caller supplies the launcher's user-data path; no game or mod files are opened.
	var temporary: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		error_message = "Could not write the launch request."
		return false
	file.store_string(JSON.stringify({"action": "launch-profile", "profile": profile_id}))
	file.flush()
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK or DirAccess.rename_absolute(temporary, path) != OK:
		error_message = "Could not commit the launch request."
		DirAccess.remove_absolute(temporary)
		return false
	should_quit = true
	return true

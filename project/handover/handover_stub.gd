extends Node
## Start scene of an ORIGINAL player folder that an updated launcher has healed (issue #96).
##
## Why it exists: an older launcher left in the folder the player unzipped never reads the version pointer, so every
## start through that folder (Revised Launcher.exe, the shortcut, EAWR.exe) ran the old version. The updated launcher points
## this folder's start scene here. The stub is SELF-CONTAINED (no class_name types): it runs in the old project's
## context next to the old service and talks to nobody.
##
## It picks the version the updater selected (current.json, else previous.json), asks the native parent to run the
## update helper after this manager exits (the same action file the launcher's own "Install and restart" writes) and
## quits. Whenever anything is missing it just opens the folder's own launcher, so the stub never makes things worse.
## The target lives under versions/, whose launcher starts the normal scene: a hand-over never hands over again.

const FALLBACK_SCENE: String = "res://main.tscn"
const VERIFIED: String = ".verified"
const CONFIRMED: String = ".confirmed"
const HELPER: String = "res://handover/apply_update_helper.gd"
const MAX_UNCONFIRMED_TRIES: int = 2

## Test hooks: the folders and the helper source the stub works with. Empty means the real ones.
var updates_root: String = ""
var player_root: String = ""
var helper_source: String = HELPER


func _ready() -> void:
	var arguments: Dictionary = _arguments()
	var version: String = _target_version()
	if not version.is_empty() and _hand_over(version, arguments):
		get_tree().quit(0)
	else:
		_open_own_launcher.call_deferred()


func _open_own_launcher() -> void:
	get_tree().change_scene_to_file(FALLBACK_SCENE)


## "--name value" pairs of the command line (before or after "--"), like the launcher reads them.
func _arguments() -> Dictionary:
	var found: Dictionary = {}
	var all: PackedStringArray = OS.get_cmdline_args()
	all.append_array(OS.get_cmdline_user_args())
	for index: int in range(all.size() - 1):
		if all[index].begins_with("--") and not all[index + 1].begins_with("--"):
			found[all[index]] = all[index + 1]
	return found


func _updates_root() -> String:
	if not updates_root.is_empty():
		return updates_root
	return ProjectSettings.globalize_path("user://updates").replace("\\", "/")


func _player_root() -> String:
	if not player_root.is_empty():
		return player_root
	return ProjectSettings.globalize_path("res://").replace("\\", "/").trim_suffix("/").get_base_dir()


func _read(path: String) -> Dictionary:
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	var document: Dictionary = json.data
	return document


## The selected version when its folder is verified and is not this folder: current, else previous.
func _target_version() -> String:
	for pointer: String in ["current.json", "previous.json"]:
		var version: String = str(_read(_updates_root().path_join(pointer)).get("version", ""))
		var safe: bool = not version.is_empty() and not version.contains("/") and not version.contains("\\") \
				and not version.contains("..") and not version.begins_with(".")
		if safe and FileAccess.file_exists(_updates_root().path_join("versions").path_join(version).path_join(VERIFIED)):
			return version
	return ""


## A version that never confirmed its first start is tried at most twice (the launcher's own rule); a confirmed version
## has no limit. This store may also be written by older launchers, which leave no marker: with nothing on probation,
## what they installed has come up. The count is the plain number "handoff_tries" in state.json, which the healed
## folder's own 0.2.6 launcher adds to as well (anything else it would overwrite), so the two stop together;
## UpdateStore sets it to 0 on Install and on a confirmed start.
func _may_try(version: String) -> bool:
	if FileAccess.file_exists(_updates_root().path_join("versions").path_join(version).path_join(CONFIRMED)):
		return true
	var state_path: String = _updates_root().path_join("state.json")
	var state: Dictionary = _read(state_path)
	if str(state.get("pending_confirm", "")).is_empty():
		return true
	var prior: Variant = state.get("handoff_tries", 0)
	var tries: int = 1
	if prior is int or prior is float:
		var count: float = prior
		tries = int(count) + 1
	state["handoff_tries"] = tries
	var file: FileAccess = FileAccess.open(state_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(state, "\t"))
		file.close()
	return tries <= MAX_UNCONFIRMED_TRIES


func _hand_over(version: String, arguments: Dictionary) -> bool:
	var action: String = str(arguments.get("--eawr-launch-loop", ""))
	var user_data: String = str(arguments.get("--user-data", ""))
	if user_data.is_empty() and not action.is_empty():
		user_data = action.get_base_dir().get_base_dir()
		var instance_name: String = user_data.get_file()
		if user_data.get_base_dir().get_file() == "instances" and instance_name.is_valid_int() and int(instance_name) >= 2 and int(instance_name) <= 8:
			user_data = user_data.get_base_dir().get_base_dir()
	if action.is_empty() or user_data.is_empty():
		return false
	var old_root: String = _player_root()
	var new_root: String = _updates_root().path_join("versions").path_join(version)
	if new_root == old_root or not FileAccess.file_exists(new_root.path_join("EAWR.exe")) or not _may_try(version):
		return false
	var helper: String = _updates_root().path_join("helper").path_join("apply_update_helper.gd")
	DirAccess.make_dir_recursive_absolute(helper.get_base_dir())
	if DirAccess.copy_absolute(ProjectSettings.globalize_path(helper_source), helper) != OK:
		return false
	var native: PackedStringArray = ["--mods", "--user-data", user_data, "--game-root", str(arguments.get("--eawr-game-root", ""))]
	var command: Array = ["--headless", "--script", helper, "--", "--root", _updates_root(), "--wait-pid", str(OS.get_process_id()),
			"--exe", new_root.path_join("EAWR.exe")]
	for item: String in native:
		command.append_array(["--arg", item])
	command.append_array(["--old-exe", old_root.path_join("EAWR.exe")])
	for item: String in native:
		command.append_array(["--old-arg", item])
	var temp: String = action + ".tmp"
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"action": "apply-update", "executable": OS.get_executable_path(), "arguments": command}, "\t"))
	file.close()
	return DirAccess.rename_absolute(temp, action) == OK

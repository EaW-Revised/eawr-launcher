class_name GameWindowPlace
extends RefCounted
## Which monitor the game last used, read from the game's own window-place file (#8382).
##
## The game writes `eawr-window.cfg` in its user-data folder when it exits: the whole monitor rectangle it was on
## and its window position. The manager reads the MONITOR line only, so it can open on another monitor and never
## on top of the game; it never reads the game's size or position and never writes this file.

const FILE: String = "eawr-window.cfg"
## The game's Godot project name (config/name of the viewer project): its user:// folder is named after it.
const GAME_PROJECT: String = "EAWR Viewer"


## The game's user-data folder: Godot's per-user data folder plus app_userdata/<project name>.
static func game_folder() -> String:
	var godot_folder: String = "Godot" if OS.get_name() == "Windows" else "godot"
	return OS.get_data_dir().path_join(godot_folder).path_join("app_userdata").path_join(GAME_PROJECT)


## The game's user-data folder under a redirected data folder: an extra instance's game runs with
## APPDATA (Windows) or XDG_DATA_HOME (Linux) = <user-data>/instances/<n>/appdata.
static func folder_under_appdata(appdata: String) -> String:
	var godot_folder: String = "Godot" if OS.get_name() == "Windows" else "godot"
	return appdata.path_join(godot_folder).path_join("app_userdata").path_join(GAME_PROJECT)


## The monitor rectangle (desktop pixels) in `folder`'s file, or an empty Rect2i when the file is missing, from
## another version or damaged. An empty `folder` means the game's own user-data folder.
static func monitor(folder: String = "") -> Rect2i:
	var path: String = (folder if not folder.is_empty() else game_folder()).path_join(FILE)
	if not FileAccess.file_exists(path):
		return Rect2i()
	return parse(FileAccess.get_file_as_string(path))


static func parse(text: String) -> Rect2i:
	var lines: PackedStringArray = text.replace("\r", "").split("\n")
	if lines.is_empty() or lines[0] != "eawr-window 1":
		return Rect2i()
	for line: String in lines:
		if not line.begins_with("screen="):
			continue
		var parts: PackedStringArray = line.substr(7).split(",")
		if parts.size() != 4:
			return Rect2i()
		for part: String in parts:
			if not part.is_valid_int():
				return Rect2i()
		var width: int = parts[2].to_int()
		var height: int = parts[3].to_int()
		if width <= 0 or height <= 0:
			return Rect2i()
		return Rect2i(parts[0].to_int(), parts[1].to_int(), width, height)
	return Rect2i()

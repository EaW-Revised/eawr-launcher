class_name GameWindowPlace
extends RefCounted
## Which monitor the game last used, read from the game's own window-place file (#8382).
##
## The game writes `eawr-window.cfg` in its user-data folder when it exits: the whole monitor rectangle it was on
## and its window position. The manager uses the MONITOR line to open on another monitor, never on top of the game.
## It never takes the game's place for itself and never writes either of the game's files; the position and the
## requested size are read only to recognise a stored manager rectangle that is really the game's window
## (MainWindowGeometry.looks_like_game, owner 12-09: the launcher opened at the game's place and size).

const FILE: String = "eawr-window.cfg"
const SETTINGS_FILE: String = "eawr-settings.cfg"
## The game's Godot project name (config/name of the viewer project): its user:// folder is named after it.
const GAME_PROJECT: String = "EAWR Viewer"


## The game's user-data folder: Godot's per-user data folder plus app_userdata/<project name>.
static func game_folder() -> String:
	return OS.get_data_dir().path_join("godot" if OS.get_name() == "Linux" else "Godot").path_join("app_userdata").path_join(GAME_PROJECT)


## The game's user-data folder under a redirected APPDATA folder: an extra instance's game runs with
## APPDATA, XDG_DATA_HOME or on macOS HOME = <user-data>/instances/<n>/appdata.
static func folder_under_appdata(appdata: String, platform: String = "Windows") -> String:
	var godot_folder: String = {"Linux": "godot", HostPlatform.MACOS: "Library/Application Support/Godot"}.get(platform, "Godot")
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


## The game's last window position (the `position=` line) or null when it has none.
static func parse_position(text: String) -> Variant:
	var lines: PackedStringArray = text.replace("\r", "").split("\n")
	if lines.is_empty() or lines[0] != "eawr-window 1":
		return null
	for line: String in lines:
		if not line.begins_with("position="):
			continue
		var parts: PackedStringArray = line.substr(9).split(",")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			return null
		return Vector2i(parts[0].to_int(), parts[1].to_int())
	return null


## The windowed size the game asks for (`video.window_width` / `video.window_height` of its settings file), or an
## empty Vector2i when either is missing.
static func parse_size(text: String) -> Vector2i:
	var width: int = 0
	var height: int = 0
	for line: String in text.replace("\r", "").split("\n"):
		if line.begins_with("video.window_width=") and line.substr(19).is_valid_int():
			width = line.substr(19).to_int()
		elif line.begins_with("video.window_height=") and line.substr(20).is_valid_int():
			height = line.substr(20).to_int()
	return Vector2i(width, height) if width > 0 and height > 0 else Vector2i()


## What the game last stored about its own window, read only: {"position": Vector2i or null, "size": Vector2i}.
## An empty `folder` means the game's own user-data folder. On Linux a stored 0,0 is no position: Wayland has none,
## so the game and the manager both read 0,0 there and that corner says nothing.
static func place(folder: String = "", platform: String = OS.get_name()) -> Dictionary:
	var base: String = folder if not folder.is_empty() else game_folder()
	var position: Variant = null
	if FileAccess.file_exists(base.path_join(FILE)):
		position = parse_position(FileAccess.get_file_as_string(base.path_join(FILE)))
	if platform == "Linux" and position is Vector2i and position == Vector2i.ZERO:
		position = null
	var size: Vector2i = Vector2i()
	if FileAccess.file_exists(base.path_join(SETTINGS_FILE)):
		size = parse_size(FileAccess.get_file_as_string(base.path_join(SETTINGS_FILE)))
	return {"position": position, "size": size}

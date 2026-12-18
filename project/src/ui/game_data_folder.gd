class_name GameDataFolder
extends RefCounted
## The "Open game data folder" action in Preferences (launcher#234): the game's user-data folder, which holds its
## logs and saves. The folder is resolved the way the game resolves it, never typed in: a launcher started with
## --user-data (a redirected data folder) uses that, otherwise GameWindowPlace.game_folder() (Godot's per-user data
## folder for the game's project name: %APPDATA%\Godot\app_userdata\EAWR Viewer on Windows,
## ~/.local/share/godot/app_userdata/EAWR Viewer on Linux, XDG_DATA_HOME respected). Extra-instance folders are not
## offered.

const MISSING_NOTE: String = "The game's data folder does not exist yet. It is created the first time the game starts."
const FAILED_NOTE: String = "The data folder could not be opened. It is at: %s"

## Tests replace these: the opener (ExternalOpen, whose shell_open they replace) and the folder to open.
var opener: ExternalOpen = ExternalOpen.new()
var folder: String = ""


func _init(path: String = "") -> void:
	folder = path if not path.is_empty() else resolve({})


## --user-data of the launcher's own command line when it has one, else the game's own folder.
## `data_dir` and `platform` are Godot's per-user data root and the OS name; tests pass both to check each platform.
static func resolve(options: Dictionary, data_dir: String = "", platform: String = "") -> String:
	var redirected: String = LauncherArguments.user_data(options)
	if not redirected.is_empty():
		return redirected
	return GameWindowPlace.folder_under_appdata(data_dir if not data_dir.is_empty() else OS.get_data_dir(), platform if not platform.is_empty() else OS.get_name())


## Opens the folder in the system's file manager (OS.shell_open: Explorer, or xdg-open on Linux). Returns "" when it
## opened, else the plain sentence for the player.
func open() -> String:
	if opener.folder_exists.call(folder) != true:
		return MISSING_NOTE
	return "" if opener.open_folder(folder) else FAILED_NOTE % folder

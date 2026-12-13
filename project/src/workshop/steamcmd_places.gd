class_name SteamCmdPlaces
extends RefCounted
## Where SteamCMD comes from and where it lives. It is Valve's program: fetched from Valve on the player's request, never
## shipped with the launcher.

const APP: String = "32470" # Empire at War with Forces of Corruption; its Workshop items too
const SOURCE: String = "https://steamcdn-a.akamaihd.net/client/installer/"
const ARCHIVES: Dictionary[String, String] = {"Windows": "steamcmd.zip", "Linux": "steamcmd_linux.tar.gz", "macOS": "steamcmd_osx.tar.gz"}
const ROOT: String = "user://steamcmd"
const FILES_FOLDER: String = "EAWR Steam files"


static func supported(platform: String = OS.get_name()) -> bool:
	return ARCHIVES.has(platform)


static func archive_url(platform: String = OS.get_name()) -> String:
	return SOURCE + ARCHIVES[platform] if supported(platform) else ""


static func root() -> String:
	return ProjectSettings.globalize_path(ROOT)


## Valve's program. SteamCMD updates itself in this folder.
static func program_dir() -> String:
	return root().path_join("program")


static func program(directory: String = program_dir(), platform: String = OS.get_name()) -> String:
	return directory.path_join("steamcmd.exe" if platform == "Windows" else "steamcmd.sh")


static func installed() -> bool:
	return FileAccess.file_exists(program())


## The home folder SteamCMD gets on Linux and macOS, so that it never reads or changes the player's own Steam.
static func session_dir() -> String:
	return root().path_join("session")


## The folder offered for games and mods. Not Documents, which is often synced to a cloud.
static func default_files_dir() -> String:
	var home: String = OS.get_environment("USERPROFILE" if OS.get_name() == "Windows" else "HOME")
	return home.replace("\\", "/").path_join(FILES_FOLDER) if not home.is_empty() else ""


static func item_dir(files_dir: String, id: String) -> String:
	return files_dir.path_join("steamapps/workshop/content").path_join(APP).path_join(id)


## The list of downloads and the start script of the current run.
static func run_dir() -> String:
	return root().path_join("run")


static func log_dirs() -> PackedStringArray:
	return PackedStringArray([program_dir().path_join("logs"), program_dir().path_join("linux32/logs"),
		session_dir().path_join("Steam/logs"), session_dir().path_join("Library/Application Support/Steam/logs")])


static func log_text() -> String:
	for directory: String in log_dirs():
		var path: String = directory.path_join("console_log.txt")
		if FileAccess.file_exists(path):
			return FileAccess.get_file_as_string(path)
	return ""


## SteamCMD's logs hold the account name.
static func delete_logs() -> void:
	for directory: String in log_dirs():
		UpdateStore.remove_tree(directory)


## Removes SteamCMD with its saved login, logs and everything else it stored. Downloads are elsewhere and stay.
static func delete_all() -> bool:
	return UpdateStore.remove_tree(root())

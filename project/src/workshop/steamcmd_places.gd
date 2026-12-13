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

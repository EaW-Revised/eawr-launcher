class_name SteamStart
extends RefCounted
## "Start EAWR from Steam": puts EAWR's stand-in program in place of the entry Steam starts for Forces of Corruption
## (runme2.exe at the install root), keeps the original beside it and puts it back. Only files at the install root
## change, and no Steam file is ever added. The stand-in comes with the EAWR kit; a kit without it offers nothing.

enum State {
	UNAVAILABLE,  ## no stand-in in this kit, or not a Steam install
	OFF,
	ON,
	UNDONE,  ## the original is still kept, but Steam put a file of its own back (update, Verify integrity)
	NO_ORIGINAL,  ## the stand-in is in place and the kept original is gone
}

const STAND_IN: String = "eawr_steam_start.exe"
const ENTRY: String = "runme2.exe"
const KEPT: String = "runme2.eawr-original.exe"
const SETTINGS: String = "runme2.eawr.json"
const RESTORE: String = "Restore Steam launch (EAWR).cmd"
## Only the Steam edition has this beside the game.
const STEAM_LIBRARY: String = "corruption/steam_api64.dll"
const VERIFY_HINT: String = "In Steam, open the game's Properties, Installed Files, and choose Verify integrity of game files."

## Restores by hand, also after EAWR was deleted. It never copies the kept original over a file Steam put back.
const RESTORE_SCRIPT: String = """@echo off
rem Puts the game's own Forces of Corruption entry back after "Start EAWR from Steam".
cd /d "%~dp0"
if not exist runme2.exe goto restore
findstr /m /c:"EAWR-STEAM-STANDIN" runme2.exe >nul 2>&1
if errorlevel 1 goto clean
:restore
if not exist runme2.eawr-original.exe goto missing
copy /y runme2.eawr-original.exe runme2.exe >nul
if errorlevel 1 goto failed
:clean
del /q runme2.eawr-original.exe runme2.eawr.json >nul 2>&1
echo Steam starts the original game again.
pause
(goto) 2>nul & del "%~f0"
:missing
echo The original file is missing. In Steam: Properties, Installed Files, Verify integrity of game files.
pause
exit /b 1
:failed
echo Could not restore. Close the game, then run this again.
pause
exit /b 1
"""

var game: String = ""
var kit: String = ""


func _init(game_root: String = "", kit_folder: String = "") -> void:
	game = game_root
	kit = kit_folder


func state() -> State:
	if game.is_empty() or not FileAccess.file_exists(game.path_join(STEAM_LIBRARY)):
		return State.UNAVAILABLE
	var kept: bool = FileAccess.file_exists(_at(KEPT))
	if _entry_is_ours():
		return State.ON if kept else State.NO_ORIGINAL
	if kept:
		return State.UNDONE
	if FileAccess.file_exists(_at(ENTRY)) and _kit_ready():
		return State.OFF
	return State.UNAVAILABLE


## Returns "" on success, else the message for the player. A failure leaves Steam's entry as it was.
func turn_on() -> String:
	if not _kit_ready():
		return "This EAWR folder has no Steam start program."
	var ours: bool = _entry_is_ours()
	if ours and not FileAccess.file_exists(_at(KEPT)):
		return "The original game file is missing. " + VERIFY_HINT
	if not ours and not FileAccess.file_exists(_at(ENTRY)):
		return "Steam's start file is missing. " + VERIFY_HINT
	# Whatever Steam has there now is the original, also a newer one after a game update.
	if not ours and not _replace(_at(ENTRY), _at(KEPT)):
		return "The original game file could not be kept. Nothing was changed."
	if not _write(SETTINGS, JSON.stringify({"eawr": _native(kit.path_join("EAWR.exe")),
			"standin_sha256": FileAccess.get_sha256(kit.path_join(STAND_IN))})) \
			or not _write(RESTORE, RESTORE_SCRIPT.replace("\n", "\r\n")) \
			or not _replace(kit.path_join(STAND_IN), _at(ENTRY)):
		if not ours:
			_remove_own_files()
		return "Steam's start file could not be replaced. Close the game and try again."
	return ""


## Puts the original back. A file Steam restored or updated itself stays; only our own files go then.
func turn_off() -> String:
	if _entry_is_ours() or not FileAccess.file_exists(_at(ENTRY)):
		if not FileAccess.file_exists(_at(KEPT)):
			return "The original game file is missing. " + VERIFY_HINT
		if not _replace(_at(KEPT), _at(ENTRY)):
			return "Steam's start file could not be restored. Close the game and try again."
	_remove_own_files()
	return ""


## While on: follows an EAWR folder that moved and a newer stand-in. Returns "" or a message.
func refresh() -> String:
	if state() != State.ON or not _kit_ready():
		return ""
	var settings: Dictionary = _settings()
	if str(settings.get("eawr", "")) == _native(kit.path_join("EAWR.exe")) \
			and FileAccess.get_sha256(_at(ENTRY)) == FileAccess.get_sha256(kit.path_join(STAND_IN)):
		return ""
	return turn_on()


func _kit_ready() -> bool:
	return not kit.is_empty() and FileAccess.file_exists(kit.path_join(STAND_IN)) \
		and FileAccess.file_exists(kit.path_join("EAWR.exe"))


## This kit's stand-in, or the one an earlier version installed (its hash is in our settings file).
func _entry_is_ours() -> bool:
	if not FileAccess.file_exists(_at(ENTRY)):
		return false
	var hash: String = FileAccess.get_sha256(_at(ENTRY))
	if hash == str(_settings().get("standin_sha256", "")):
		return true
	return FileAccess.file_exists(kit.path_join(STAND_IN)) and hash == FileAccess.get_sha256(kit.path_join(STAND_IN))


func _settings() -> Dictionary:
	if not FileAccess.file_exists(_at(SETTINGS)):
		return {}
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(_at(SETTINGS))) != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	return data


func _at(file_name: String) -> String:
	return game.path_join(file_name)


func _write(file_name: String, text: String) -> bool:
	var file: FileAccess = FileAccess.open(_at(file_name), FileAccess.WRITE)
	if file == null:
		return false
	var stored: bool = file.store_string(text)
	file.close()
	return stored


func _remove_own_files() -> void:
	for file_name: String in [KEPT, SETTINGS, RESTORE]:
		if FileAccess.file_exists(_at(file_name)):
			DirAccess.remove_absolute(_at(file_name))


## Copies beside the target first and renames over it, so the target is never half written.
static func _replace(source: String, target: String) -> bool:
	var staged: String = target + ".eawr-new"
	var copied: bool = DirAccess.copy_absolute(source, staged) == OK \
		and FileAccess.get_sha256(staged) == FileAccess.get_sha256(source)
	if copied and DirAccess.rename_absolute(staged, target) == OK:
		return true
	if FileAccess.file_exists(staged):
		DirAccess.remove_absolute(staged)
	return false


static func _native(path: String) -> String:
	return path.replace("/", "\\") if OS.get_name() == "Windows" else path

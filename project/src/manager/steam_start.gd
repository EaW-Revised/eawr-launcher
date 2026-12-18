class_name SteamStart
extends RefCounted
## "Start EAWR from Steam": puts EAWR's stand-in program in place of the entry Steam starts for Forces of Corruption
## (runme2.exe at the install root), keeps the original beside it and puts it back. Only files at the install root
## change, and no Steam file is ever added. The stand-in comes with the EAWR kit; a kit without it offers nothing.
## A stand-in, of any version, is known by the mark inside the file, so it is never kept or restored as the original.
## The kept original is removed only once Steam's entry is seen to be a file that is not ours.

enum State {
	UNAVAILABLE,  ## no stand-in in this kit, or not a Steam install
	OFF,
	ON,
	UNDONE,  ## the original is still kept, but Steam put a file of its own back (update, Verify integrity)
	NO_ORIGINAL,  ## the stand-in is in place and the kept original is gone
}

## What a file is, by its content. UNREADABLE is never taken to be either.
enum Kind { ABSENT, STAND_IN, OTHER, UNREADABLE }

const MARKER: String = "EAWR-STEAM-STANDIN"
## The checked copy that is about to move into place, and the old file moved out of its way.
const STAGED: String = ".eawr-new"
const ASIDE: String = ".eawr-old"
const STAND_IN: String = "eawr_steam_start.exe"
const ENTRY: String = "runme2.exe"
const KEPT: String = "runme2.eawr-original.exe"
const SETTINGS: String = "runme2.eawr.json"
const RESTORE: String = "Restore Steam launch (EAWR).cmd"
## Only the Steam edition has this beside the game.
const STEAM_LIBRARY: String = "corruption/steam_api64.dll"
const VERIFY_HINT: String = "In Steam, open the game's Properties, Installed Files, and choose Verify integrity of game files."

## Restores by hand, also after EAWR was deleted. It never copies the kept original over a file Steam put back, and
## it changes nothing unless it can search the files: the search first has to find the mark in the script itself. The
## search gets file names only (after the cd): findstr cannot open a full path with Cyrillic or CJK letters.
const RESTORE_SCRIPT: String = """@echo off
rem Puts the game's own Forces of Corruption entry back after "Start EAWR from Steam".
cd /d "%~dp0"
set "SYS=%SystemRoot%\\System32"
set "FIND=%SYS%\\findstr.exe"
"%FIND%" /m /c:"EAWR-STEAM-STANDIN" "%~nx0" >nul 2>&1
if not "%errorlevel%"=="0" goto unsearchable
if not exist runme2.exe goto restore
copy /b runme2.exe nul >nul 2>&1
if errorlevel 1 goto failed
"%FIND%" /m /c:"EAWR-STEAM-STANDIN" runme2.exe >nul 2>&1
if "%errorlevel%"=="0" goto restore
if "%errorlevel%"=="1" goto clean
goto unsearchable
:restore
if not exist runme2.eawr-original.exe goto missing
"%FIND%" /m /c:"EAWR-STEAM-STANDIN" runme2.eawr-original.exe >nul 2>&1
if not "%errorlevel%"=="1" goto missing
copy /y runme2.eawr-original.exe runme2.exe >nul
if errorlevel 1 goto failed
:clean
del /q runme2.eawr-original.exe runme2.eawr.json >nul 2>&1
del /q runme2.exe.eawr-new runme2.exe.eawr-old >nul 2>&1
del /q runme2.eawr-original.exe.eawr-new runme2.eawr-original.exe.eawr-old >nul 2>&1
echo Steam starts the original game again.
pause
(goto) 2>nul & del "%~f0"
:missing
echo The original file is missing. In Steam: Properties, Installed Files, Verify integrity of game files.
pause
exit /b 1
:unsearchable
echo Could not check the game files, so nothing was changed. In Steam: Properties, Installed Files,
echo Verify integrity of game files.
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
	var entry: Kind = _kind(_at(ENTRY))
	var kept: bool = _is_original(_kind(_at(KEPT)))
	if entry == Kind.UNREADABLE:
		return State.UNAVAILABLE
	if entry == Kind.STAND_IN:
		return State.ON if kept else State.NO_ORIGINAL
	if kept:
		return State.UNDONE
	if entry == Kind.OTHER and _kit_ready():
		return State.OFF
	return State.UNAVAILABLE


## Returns "" on success, else the message for the player. A failure leaves Steam's entry as it was.
func turn_on() -> String:
	if not _kit_ready():
		return "This EAWR folder has no Steam start program."
	_recover()
	var entry: Kind = _kind(_at(ENTRY))
	if entry == Kind.ABSENT:
		return "Steam's start file is missing. " + VERIFY_HINT
	if entry == Kind.UNREADABLE:
		return "Steam's start file could not be read. Close the game and try again."
	var ours: bool = entry == Kind.STAND_IN
	if ours and not _is_original(_kind(_at(KEPT))):
		return "The original game file is missing. " + VERIFY_HINT
	# Whatever Steam has there now is the original, also a newer one after a game update.
	if not ours and not _replace(_at(ENTRY), _at(KEPT)):
		return "The original game file could not be kept. Nothing was changed."
	if not _write(SETTINGS, JSON.stringify({"eawr": _native(kit.path_join("EAWR.exe"))})) \
			or not _write(RESTORE, RESTORE_SCRIPT.replace("\n", "\r\n")) \
			or not _replace(kit.path_join(STAND_IN), _at(ENTRY)):
		if not ours:
			_remove_own_files()
		return "Steam's start file could not be replaced. Close the game and try again."
	return ""


## Puts the original back. A file Steam restored or updated itself stays; only our own files go then.
func turn_off() -> String:
	_recover()
	var entry: Kind = _kind(_at(ENTRY))
	if entry == Kind.UNREADABLE:
		return "Steam's start file could not be read. Close the game and try again."
	if entry != Kind.OTHER:
		if not _is_original(_kind(_at(KEPT))):
			return "The original game file is missing. " + VERIFY_HINT
		if not _replace(_at(KEPT), _at(ENTRY)):
			return "Steam's start file could not be restored. Close the game and try again."
	_remove_own_files()
	return ""


## While on: follows an EAWR folder that moved and a newer stand-in. Returns "" or a message.
func refresh() -> String:
	_recover()
	if state() != State.ON or not _kit_ready():
		return ""
	var settings: Dictionary = _settings()
	if str(settings.get("eawr", "")) == _native(kit.path_join("EAWR.exe")) \
			and FileAccess.get_sha256(_at(ENTRY)) == FileAccess.get_sha256(kit.path_join(STAND_IN)):
		return ""
	return turn_on()


## A kit program without the mark is not offered: once installed it would pass for the original.
func _kit_ready() -> bool:
	return not kit.is_empty() and FileAccess.file_exists(kit.path_join("EAWR.exe")) \
		and _kind(kit.path_join(STAND_IN)) == Kind.STAND_IN


## A swap cut off between its two renames leaves no entry: put one back. Nothing is deleted.
func _recover() -> void:
	if game.is_empty() or FileAccess.file_exists(_at(ENTRY)):
		return
	if _kind(_at(KEPT)) == Kind.OTHER:
		_replace(_at(KEPT), _at(ENTRY))
	elif FileAccess.file_exists(_at(ENTRY + ASIDE)):
		DirAccess.rename_absolute(_at(ENTRY + ASIDE), _at(ENTRY))


static func _kind(path: String) -> Kind:
	if not FileAccess.file_exists(path):
		return Kind.ABSENT
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return Kind.UNREADABLE
	var length: int = file.get_length()
	var bytes: PackedByteArray = file.get_buffer(length)
	file.close()
	if bytes.size() != length:
		return Kind.UNREADABLE
	var mark: PackedByteArray = MARKER.to_ascii_buffer()
	var at: int = bytes.find(mark[0])
	while at >= 0:
		if bytes.slice(at, at + mark.size()) == mark:
			return Kind.STAND_IN
		at = bytes.find(mark[0], at + 1)
	return Kind.OTHER


## A file that is there and is not seen to be ours.
static func _is_original(kind: Kind) -> bool:
	return kind == Kind.OTHER or kind == Kind.UNREADABLE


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


## Only once Steam's entry is seen to be a file that is not ours: until then the kept copy may be the only original.
func _remove_own_files() -> void:
	if _kind(_at(ENTRY)) != Kind.OTHER:
		return
	for file_name: String in [KEPT, SETTINGS, RESTORE, ENTRY + STAGED, ENTRY + ASIDE, KEPT + STAGED, KEPT + ASIDE]:
		if FileAccess.file_exists(_at(file_name)):
			DirAccess.remove_absolute(_at(file_name))


## Puts a checked copy of source at target. The copy is made beside the target first, so it is never half written.
static func _replace(source: String, target: String) -> bool:
	var staged: String = target + STAGED
	var wanted: String = FileAccess.get_sha256(source)
	var done: bool = not wanted.is_empty() and DirAccess.copy_absolute(source, staged) == OK \
		and FileAccess.get_sha256(staged) == wanted and _move_in(staged, target)
	if FileAccess.file_exists(staged):
		DirAccess.remove_absolute(staged)
	return done


## Two renames: the old target moves aside, the copy moves in, and the old one goes back when that fails. Godot's
## rename deletes an existing destination first, so neither rename is ever given one.
static func _move_in(staged: String, target: String) -> bool:
	if not FileAccess.file_exists(target):
		return DirAccess.rename_absolute(staged, target) == OK
	var aside: String = target + ASIDE
	if FileAccess.file_exists(aside) and DirAccess.remove_absolute(aside) != OK:
		return false
	if DirAccess.rename_absolute(target, aside) != OK:
		return false
	if DirAccess.rename_absolute(staged, target) == OK:
		DirAccess.remove_absolute(aside)  # a running program cannot be removed yet; a later change removes it
		return true
	if not FileAccess.file_exists(target) and DirAccess.rename_absolute(aside, target) != OK:
		DirAccess.copy_absolute(aside, target)
	return false


static func _native(path: String) -> String:
	return path.replace("/", "\\") if OS.get_name() == "Windows" else path

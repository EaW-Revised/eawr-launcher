class_name SteamCmdRun
extends Node
## One visit to Steam: writes the list of downloads, opens SteamCMD's window, and reports what arrived once it has ended.

signal changed
## `problem` is "" when SteamCMD was able to work through the list; then `result` says what arrived.
signal finished(problem: String, result: SteamCmdLog)

const LIST: String = "downloads.txt"
const POLL_SECONDS: float = 1.0
const CLOSED: String = "The SteamCMD window was closed before the downloads were done. Start again to go on where it stopped."
const NO_WINDOW: String = "SteamCMD's window could not be opened."

var process: SteamCmdProcess = SteamCmdProcess.new()
var running: bool = false
var result: SteamCmdLog = SteamCmdLog.new()
var _ids: PackedStringArray
var _game: bool
var _wait: float = 0.0


static func account_ok(account: String) -> bool:
	return RegEx.create_from_string("^[A-Za-z0-9_][A-Za-z0-9_.@-]{0,63}$").search(account) != null


## Why downloads must not go into `folder`, or "". Steam's own folders keep their own records, which SteamCMD would change.
static func folder_problem(folder: String) -> String:
	var clean: String = folder.replace("\\", "/").simplify_path()
	if not clean.is_absolute_path() or clean.get_base_dir() == clean or clean.contains('"') or clean.contains("\n"):
		return "Choose a full folder path."
	if (clean + "/").to_lower().contains("/steamapps/") or DirAccess.dir_exists_absolute(clean.path_join("steamapps/common")) \
			or FileAccess.file_exists(clean.path_join("steam.exe")):
		return "This folder belongs to the Steam program. Choose another one."
	return ""


## SteamCMD reads this file. It holds the downloads only: no account name, no password.
static func list_text(game: bool, ids: PackedStringArray) -> String:
	var lines: PackedStringArray = ["@ShutdownOnFailedCommand 0"] # one refused mod must not stop the next
	if game:
		lines.append("app_update %s validate" % SteamCmdPlaces.APP)
	for id: String in ids:
		lines.append("workshop_download_item %s %s" % [SteamCmdPlaces.APP, id])
	return "\n".join(lines) + "\n"


static func arguments(account: String, folder: String, list: String) -> PackedStringArray:
	return PackedStringArray(["+@ShutdownOnFailedCommand", "1", "+@sSteamCmdForcePlatformType", "windows", "+force_install_dir", folder,
		"+login", account, "+runscript", list, "+quit"])


func start(account: String, folder: String, game: bool, ids: PackedStringArray) -> String:
	if running:
		return ""
	if not account_ok(account):
		return "Enter the Steam account name, the one used to log in."
	var problem: String = folder_problem(folder)
	if problem.is_empty() and DirAccess.make_dir_recursive_absolute(folder) != OK:
		problem = "The folder could not be made."
	if not problem.is_empty():
		return problem
	SteamCmdPlaces.delete_logs()
	var own: String = SteamCmdPlaces.run_dir()
	UpdateStore.remove_tree(own)
	DirAccess.make_dir_recursive_absolute(own)
	var list: String = own.path_join(LIST)
	var file: FileAccess = FileAccess.open(list, FileAccess.WRITE)
	if file == null:
		return SteamCmdSetup.DISK
	file.store_string(list_text(game, ids))
	file.close()
	_ids = ids
	_game = game
	result = SteamCmdLog.new()
	if not process.open(SteamCmdPlaces.program(), SteamCmdPlaces.session_dir(), own, arguments(account, folder, list)):
		UpdateStore.remove_tree(own)
		return NO_WINDOW
	running = true
	_wait = POLL_SECONDS
	changed.emit()
	return ""


func cancel() -> void:
	process.stop()


func done_count() -> int:
	return result.items.size() + (1 if result.game_known else 0)


func _process(delta: float) -> void:
	if not running:
		return
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = POLL_SECONDS
	var over: bool = not process.is_running() # asked first, so that the last lines are in the log
	result = SteamCmdLog.read(SteamCmdPlaces.log_text())
	if over:
		_finish()
	changed.emit()


func _finish() -> void:
	running = false
	SteamCmdPlaces.delete_logs()
	UpdateStore.remove_tree(SteamCmdPlaces.run_dir())
	var problem: String = ""
	if done_count() < _ids.size() + (1 if _game else 0):
		problem = CLOSED
		if result.login != SteamCmdLog.Reason.NONE:
			problem = "Nothing was downloaded: %s." % SteamCmdLog.WORDS[result.login]
	finished.emit(problem, result)


func _exit_tree() -> void:
	# The window belongs to the player: a download goes on when the launcher closes. Its list and log go at the next start.
	running = false

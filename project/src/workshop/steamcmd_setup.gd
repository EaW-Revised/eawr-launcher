class_name SteamCmdSetup
extends Node
## Fetches SteamCMD from Valve after the player agreed, checks it and puts it in place. Nothing is left behind when a step fails.

signal finished(problem: String)

const MAX_BYTES: int = 67108864
const OFFLINE: String = "SteamCMD could not be downloaded from Valve. Check the internet connection and try again."
const BROKEN: String = "The SteamCMD download is damaged. Try again."
const FOREIGN: String = "The downloaded program does not carry Valve's signature, so the launcher deleted it."
const DISK: String = "SteamCMD could not be saved in the launcher's data folder."

## Replaced by tests: (url, target file) -> "" or the problem, and the three blocking steps.
var fetch: Callable = _fetch
var unpack: Callable = SteamCmdProcess.unpack
var signed: Callable = SteamCmdProcess.signed_by_valve
var hidden: Callable = SteamCmdProcess.run_steamcmd
var running: bool = false
var _http: HTTPRequest
var _cancelled: bool = false


func install() -> void:
	if running or not SteamCmdPlaces.supported():
		return
	running = true
	_cancelled = false
	var incoming: String = SteamCmdPlaces.root().path_join("incoming")
	UpdateStore.remove_tree(incoming)
	var problem: String = DISK
	if DirAccess.make_dir_recursive_absolute(incoming.path_join("program")) == OK:
		var archive: String = incoming.path_join(SteamCmdPlaces.archive_url().get_file())
		problem = await fetch.call(SteamCmdPlaces.archive_url(), archive)
		if problem.is_empty() and not _cancelled:
			problem = await _check(archive, incoming.path_join("program"))
	UpdateStore.remove_tree(incoming)
	running = false
	finished.emit("" if _cancelled else problem)


func cancel() -> void:
	_cancelled = running
	if _http != null:
		_http.cancel_request()
		_http.request_completed.emit(HTTPRequest.RESULT_REQUEST_FAILED, 0, PackedStringArray(), PackedByteArray())


func _check(archive: String, staged: String) -> String:
	var thread: Thread = Thread.new()
	var work: Callable = func() -> String:
		if not unpack.call(archive, staged) or not FileAccess.file_exists(SteamCmdPlaces.program(staged)):
			return BROKEN
		return "" if signed.call(staged) else FOREIGN
	if thread.start(work) != OK:
		return DISK
	while thread.is_alive() and is_inside_tree():
		await get_tree().process_frame
	var problem: String = thread.wait_to_finish()
	if not problem.is_empty() or _cancelled:
		return problem
	UpdateStore.remove_tree(SteamCmdPlaces.program_dir())
	if DirAccess.rename_absolute(staged, SteamCmdPlaces.program_dir()) != OK:
		return DISK
	await _hidden(PackedStringArray(["+quit"])) # SteamCMD updates itself now, not in the window the player waits for
	SteamCmdPlaces.delete_logs()
	return ""


## Tells Steam to forget the saved login, then deletes everything SteamCMD stored here.
func sign_out(account: String) -> bool:
	if running:
		return false
	running = true
	if SteamCmdPlaces.installed() and SteamCmdRun.account_ok(account):
		await _hidden(PackedStringArray(["+@ShutdownOnFailedCommand", "1", "+@NoPromptForPassword", "1", "+login", account, "+logoff", "+quit"]))
	running = false
	return SteamCmdPlaces.delete_all()


func _hidden(arguments: PackedStringArray) -> void:
	var thread: Thread = Thread.new()
	if thread.start(hidden.bind(SteamCmdPlaces.program(), SteamCmdPlaces.session_dir(), arguments)) != OK:
		return
	while thread.is_alive() and is_inside_tree():
		await get_tree().process_frame
	thread.wait_to_finish()


func _fetch(url: String, target: String) -> String:
	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.max_redirects = 0
	_http.timeout = 120.0
	_http.body_size_limit = MAX_BYTES
	_http.download_file = target
	add_child(_http)
	var answer: Array = [HTTPRequest.RESULT_CANT_CONNECT, 0]
	if _http.request(url) == OK:
		answer = await _http.request_completed
	_http.queue_free()
	_http = null
	return "" if answer[0] == HTTPRequest.RESULT_SUCCESS and answer[1] == 200 else OFFLINE

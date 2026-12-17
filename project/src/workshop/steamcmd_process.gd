class_name SteamCmdProcess
extends RefCounted
## Opens Valve's SteamCMD in a normal window of its own, where the player logs in, and runs the system tools that unpack and
## check it. The launcher is not connected to that window: it cannot see what the player types there.

const VALVE_MAC_TEAM: String = "MXGJJ98X76"
const SCRIPT: String = "steamcmd-run.command"
const PID: String = "pid"
const DONE: String = "done"
## Linux has no one way to open a terminal: the first of these that exists is used, with the arguments before the program.
const TERMINALS: Dictionary[String, Array] = {"xdg-terminal-exec": [], "x-terminal-emulator": ["-e"], "gnome-terminal": ["--"],
	"konsole": ["-e"], "kgx": ["--"], "ptyxis": ["--"], "xfce4-terminal": ["-x"], "alacritty": ["-e"], "kitty": [], "xterm": ["-e"]}

## Replaced by tests: (script) -> bool, opens the POSIX script in a window.
var open_script: Callable = _open_terminal
var _folder: String
var _pid: int = -1
var _opened_at: int = 0
const OPEN_LIMIT_MSEC: int = 20000


## `arguments` are visible to other programs. `folder` is this run's own folder; it holds the script with those arguments.
func open(program: String, session_dir: String, folder: String, arguments: PackedStringArray) -> bool:
	_folder = folder
	_pid = -1
	_opened_at = Time.get_ticks_msec()
	if not HostPlatform.posix():
		_pid = OS.create_process(program, arguments, true)
		return _pid > 0
	var path: String = folder.path_join(SCRIPT)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null or DirAccess.make_dir_recursive_absolute(session_dir) != OK:
		return false
	file.store_string(script_text(program, session_dir, folder, arguments))
	file.close()
	return FileAccess.set_unix_permissions(path, 0x1C0) == OK and open_script.call(path) # 0x1C0: the player only, rwx


static func script_text(program: String, session_dir: String, folder: String, arguments: PackedStringArray) -> String:
	var command: PackedStringArray = PackedStringArray([quoted(program)])
	for argument: String in arguments:
		command.append(quoted(argument))
	return "\n".join(PackedStringArray(["#!/bin/sh", "echo $$ > " + quoted(folder.path_join(PID)),
		"trap 'echo > %s' EXIT" % quoted(folder.path_join(DONE)).replace("'", "'\\''"), "trap 'exit 1' HUP INT TERM",
		"HOME=%s; export HOME" % quoted(session_dir), " ".join(command),
		"echo; echo 'SteamCMD has ended. Go back to the launcher; this window can be closed.'", ""]))


static func quoted(text: String) -> String:
	return "'" + text.replace("'", "'\\''") + "'"


## True until SteamCMD has ended or its window was closed.
func is_running() -> bool:
	if not HostPlatform.posix():
		return _pid > 0 and OS.is_process_running(_pid)
	if _folder.is_empty() or FileAccess.file_exists(_folder.path_join(DONE)):
		return false
	var pid: int = _script_pid()
	if pid <= 0:
		return Time.get_ticks_msec() - _opened_at < OPEN_LIMIT_MSEC # the window is still opening
	return OS.execute("/bin/kill", PackedStringArray(["-0", str(pid)])) == 0


## Ends SteamCMD. What it has downloaded stays.
func stop() -> void:
	if not is_running():
		return
	if not HostPlatform.posix():
		OS.kill(_pid)
	elif _script_pid() > 0:
		var output: Array = []
		OS.execute("/bin/ps", PackedStringArray(["-A", "-o", "pid=,ppid="]), output)
		for pid: int in family(_script_pid(), "".join(output)):
			OS.execute("/bin/kill", PackedStringArray(["-TERM", str(pid)]))


## `root` and everything it started, parents first so that none starts something new, from ps's "pid ppid" lines.
static func family(root: int, table: String) -> PackedInt32Array:
	var result: PackedInt32Array = PackedInt32Array([root])
	for line: String in table.split("\n", false):
		var row: PackedStringArray = line.split(" ", false)
		if row.size() == 2 and row[1].to_int() == root and row[0].to_int() != root:
			result.append_array(family(row[0].to_int(), table))
	return result


func _script_pid() -> int:
	var path: String = _folder.path_join(PID)
	return FileAccess.get_file_as_string(path).strip_edges().to_int() if FileAccess.file_exists(path) else 0


static func _open_terminal(script: String) -> bool:
	if OS.get_name() == HostPlatform.MACOS:
		return run_hidden("/usr/bin/open", PackedStringArray(["-a", "Terminal", script])) == 0
	for name: String in TERMINALS:
		for directory: String in OS.get_environment("PATH").split(":", false):
			if FileAccess.file_exists(directory.path_join(name)):
				return OS.create_process(directory.path_join(name), PackedStringArray(TERMINALS[name] + [script])) > 0
	return false


## Runs a program to its end without a window and gives its exit code. Blocks. Not OS.execute: on Linux and macOS that hands
## the arguments to a shell, which expands "$" and backticks in a folder name.
static func run_hidden(program: String, arguments: PackedStringArray) -> int:
	var pid: int = OS.create_process(program, arguments)
	if pid <= 0:
		return -1
	while OS.is_process_running(pid):
		OS.delay_msec(50)
	return OS.get_process_exit_code(pid)


## SteamCMD without a window and without a login question, for its own update and for signing out.
static func run_steamcmd(program: String, session_dir: String, arguments: PackedStringArray) -> void:
	if HostPlatform.posix():
		DirAccess.make_dir_recursive_absolute(session_dir)
		run_hidden("/bin/sh", PackedStringArray(["-c", 'HOME="$1"; export HOME; shift; exec "$@" </dev/null >/dev/null 2>&1', "steamcmd", session_dir, program]) + arguments)
	else:
		run_hidden(program, arguments)


## Unpacks Valve's archive into the empty folder `target`. Blocks: call it from a worker thread.
static func unpack(archive: String, target: String) -> bool:
	if not archive.ends_with(".zip"):
		return run_hidden("/usr/bin/tar" if FileAccess.file_exists("/usr/bin/tar") else "/bin/tar", PackedStringArray(["-xzf", archive, "-C", target])) == 0
	var zip: ZIPReader = ZIPReader.new()
	if zip.open(archive) != OK:
		return false
	var bytes: PackedByteArray = zip.read_file("steamcmd.exe")
	zip.close()
	var file: FileAccess = FileAccess.open(target.path_join("steamcmd.exe"), FileAccess.WRITE)
	if bytes.is_empty() or file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	return file.get_error() == OK


## True when Valve signed the program in `directory`. Linux has no such signature. Blocks like unpack().
static func signed_by_valve(directory: String, platform: String = OS.get_name()) -> bool:
	if platform == HostPlatform.MACOS:
		var rule: String = '=anchor apple generic and certificate leaf[subject.OU] = "%s"' % VALVE_MAC_TEAM
		var files: PackedStringArray = [directory.path_join("steamcmd")]
		for name: String in DirAccess.get_files_at(directory):
			if name.ends_with(".dylib"):
				files.append(directory.path_join(name))
		for path: String in files:
			if run_hidden("/usr/bin/codesign", PackedStringArray(["--verify", "-R", rule, path])) != 0:
				return false
		return true
	if platform == "Windows":
		var output: Array = []
		var shell: String = OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
		var quoted: String = directory.path_join("steamcmd.exe").replace("/", "\\").replace("'", "''")
		var command: String = "$s = Get-AuthenticodeSignature -LiteralPath '%s'; $s.Status; $s.SignerCertificate.Subject" % quoted
		return OS.execute(shell, PackedStringArray(["-NoProfile", "-NonInteractive", "-Command", command]), output) == 0 \
			and windows_signature_ok("".join(output))
	return true


static func windows_signature_ok(answer: String) -> bool:
	var lines: PackedStringArray = answer.replace("\r", "").strip_edges().split("\n")
	var valve: RegEx = RegEx.create_from_string('(^|, )O="?Valve( Corp\\.?| Corporation)?"?(,|$)')
	return lines.size() == 2 and lines[0].strip_edges() == "Valid" and valve.search(lines[1].strip_edges()) != null

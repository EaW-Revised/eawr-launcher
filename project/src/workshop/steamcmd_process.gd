class_name SteamCmdProcess
extends RefCounted
## Starts Valve's SteamCMD without a window and talks to it over its input and output, and runs the system tools that unpack
## and check it. What SteamCMD prints can hold the account name: it goes to SteamCmdTalk only, never into a log or a message.

const VALVE_MAC_TEAM: String = "MXGJJ98X76"
const READ_CHUNK: int = 65536

var _stdio: FileAccess
var _stderr: FileAccess
var _pid: int = -1


## `arguments` are visible to other programs: only settings and folders belong there.
func start(program: String, session_dir: String, arguments: PackedStringArray) -> bool:
	if is_running() or not FileAccess.file_exists(program):
		return false
	var started: Dictionary
	if HostPlatform.posix():
		DirAccess.make_dir_recursive_absolute(session_dir)
		var grouped: PackedStringArray = ["-c", 'HOME="$1"; export HOME; shift; "$@" 2>&1; /bin/kill -KILL -- -$$', "eawr-owned", session_dir, program]
		grouped.append_array(arguments)
		started = OS.execute_with_pipe("/bin/sh", grouped, false)
	else:
		started = OS.execute_with_pipe(program, arguments, false)
	_stdio = started.get("stdio", null)
	_stderr = started.get("stderr", null)
	_pid = started.get("pid", -1)
	if _stdio == null or _pid <= 0:
		stop()
		return false
	return true


func is_running() -> bool:
	return _pid > 0 and OS.is_process_running(_pid)


## What arrived since the last call. The last line may be incomplete: SteamCMD's questions end without a line break.
func read() -> PackedByteArray:
	if _stderr != null:
		_drain(_stderr) # a full pipe would block SteamCMD
	return _drain(_stdio) if _stdio != null else PackedByteArray()


func send(line: String) -> bool:
	if _stdio == null or not is_running():
		return false
	_stdio.store_buffer((line + "\n").to_utf8_buffer())
	_stdio.flush()
	return _stdio.get_error() == OK


## Ends SteamCMD and the programs it started. What it has downloaded stays.
func stop() -> void:
	if _pid > 0 and OS.is_process_running(_pid):
		if HostPlatform.posix():
			OS.execute("/bin/kill", PackedStringArray(["-KILL", "--", "-%d" % _pid]))
		else:
			OS.kill(_pid)
	_pid = -1
	for pipe: FileAccess in [_stdio, _stderr]:
		if pipe != null:
			pipe.close()
	_stdio = null
	_stderr = null


static func _drain(pipe: FileAccess) -> PackedByteArray:
	var received: PackedByteArray = PackedByteArray()
	while true:
		var chunk: PackedByteArray = pipe.get_buffer(READ_CHUNK)
		received.append_array(chunk)
		if chunk.size() < READ_CHUNK:
			break
	return received


## Unpacks Valve's archive into the empty folder `target`. Blocks: call it from a worker thread.
static func unpack(archive: String, target: String) -> bool:
	if not archive.ends_with(".zip"):
		return OS.execute("/usr/bin/tar" if FileAccess.file_exists("/usr/bin/tar") else "/bin/tar", PackedStringArray(["-xzf", archive, "-C", target])) == 0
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
			if OS.execute("/usr/bin/codesign", PackedStringArray(["--verify", "-R", rule, path])) != 0:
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

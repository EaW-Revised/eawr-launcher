class_name UpdateApply
extends RefCounted
## Hands the restart to the helper: copy it out of the folder that will be replaced, start it with no console
## window, then the caller quits. The helper waits for this process, then starts the new launcher.

const HELPER_SOURCE: String = "res://src/updater/apply_update_helper.gd"


## Arguments that name a file or folder under old_root are rewritten to the same place under new_root
## (the service, the game project and the like all live inside the version folder).
static func remap_arguments(arguments: PackedStringArray, old_root: String, new_root: String) -> PackedStringArray:
	var mapped: PackedStringArray = PackedStringArray()
	var old_base: String = old_root.replace("\\", "/").trim_suffix("/")
	for argument: String in arguments:
		var normal: String = argument.replace("\\", "/")
		if not old_base.is_empty() and (normal == old_base or normal.begins_with(old_base + "/")):
			mapped.append(new_root.trim_suffix("/") + normal.substr(old_base.length()))
		else:
			mapped.append(argument)
	return mapped


## The new launcher's arguments: "--path <new>/launcher" replaces the old --path, every path under old_root moves
## to new_root. `arguments` is the old process's engine arguments, then "--", then its user arguments.
static func relaunch_arguments(arguments: PackedStringArray, old_root: String, new_root: String) -> PackedStringArray:
	var kept: PackedStringArray = PackedStringArray()
	var skip: bool = false
	for argument: String in arguments:
		if skip:
			skip = false
		elif argument == "--path":
			skip = true
		else:
			kept.append(argument)
	var result: PackedStringArray = PackedStringArray(["--path", new_root.trim_suffix("/") + "/launcher"])
	result.append_array(remap_arguments(kept, old_root, new_root))
	return result


## The helper's command line (after the script path). `launcher_arguments` are the new launcher's arguments.
static func helper_arguments(root: String, parent_pid: int, godot: String, launcher_arguments: PackedStringArray,
		old_launcher_arguments: PackedStringArray, old_executable: String = "") -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray(["--", "--root", root, "--wait-pid", str(parent_pid), "--exe", godot])
	for argument: String in launcher_arguments:
		result.append_array(["--arg", argument])
	result.append_array(["--old-exe", godot if old_executable.is_empty() else old_executable])
	for argument: String in old_launcher_arguments:
		result.append_array(["--old-arg", argument])
	return result


## Copies the helper into `root/helper/` and starts it. Returns the helper's process id (> 0) or -1.
static func start_helper(root: String, godot: String, helper_args: PackedStringArray) -> int:
	var command: PackedStringArray = prepare_helper(root, helper_args)
	return OS.create_process(godot, command, false) if not command.is_empty() else -1


## A contained manager asks its native parent to start this command after the manager exits.
static func prepare_helper(root: String, helper_args: PackedStringArray) -> PackedStringArray:
	var folder: String = root.path_join("helper")
	DirAccess.make_dir_recursive_absolute(folder)
	var copy: String = folder.path_join("apply_update_helper.gd")
	var copied: Error = DirAccess.copy_absolute(ProjectSettings.globalize_path(HELPER_SOURCE), copy)
	if copied != OK:
		print("eawr-updater: helper copy failed: Error %d (%s)" % [copied, error_string(copied)])
		return PackedStringArray()
	var command: PackedStringArray = PackedStringArray(["--headless", "--script", copy])
	command.append_array(helper_args)
	return command


## Migrate the original install's owned desktop link before retiring its old entry point.
static func migrate_shortcut(executable: String) -> bool:
	if OS.get_name() != "Windows":
		return true
	var output: Array = []
	return OS.execute(executable, PackedStringArray(["--migrate-shortcut"]), output) == 0


## Linux AppImage restart: starts the sh watchdog (UpdateAppImage.watchdog_arguments) detached. The process id, or -1.
static func start_shell(arguments: PackedStringArray) -> int:
	var prepared: PackedStringArray = prepare_shell(arguments)
	return OS.create_process("/bin/sh", prepared, false) if not prepared.is_empty() else -1


## Runs /bin/sh to completion (the watchdog tests). The exit code.
static func run_shell(arguments: PackedStringArray) -> int:
	var output: Array = []
	var prepared: PackedStringArray = prepare_shell(arguments)
	return OS.execute("/bin/sh", prepared, output) if not prepared.is_empty() else -1


## The engine's process launcher expands shell variables in inline arguments on Linux. A script file keeps
## the shell program intact; it removes itself after the shell has opened it.
static func prepare_shell(arguments: PackedStringArray) -> PackedStringArray:
	if arguments.size() < 3 or arguments[0] != "-c":
		return arguments
	var path: String = ProjectSettings.globalize_path("user://update-shell-%s.sh" % Crypto.new().generate_random_bytes(16).hex_encode())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return PackedStringArray()
	file.store_string("rm -f -- \"$0\"\n" + arguments[1])
	file.close()
	var prepared: PackedStringArray = PackedStringArray([path])
	prepared.append_array(arguments.slice(3))
	return prepared


static func check_image(path: String, seconds: int, extracted: bool = false) -> Dictionary:
	# A private temporary HOME and data directory also isolate native and engine startup logs.
	var script: String = """tmp=$(mktemp -d) || exit 125
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
if [ "$3" = 1 ]; then export APPIMAGE_EXTRACT_AND_RUN=1; fi
HOME="$tmp" XDG_DATA_HOME="$tmp" XDG_CONFIG_HOME="$tmp" XDG_CACHE_HOME="$tmp" APPDATA="$tmp" timeout "$2" "$1" --eawr-self-check >"$tmp/out" 2>"$tmp/err"
code=$?
if grep -q EAWR_SELF_CHECK_OK "$tmp/out"; then echo marker; else echo missing; fi
echo "$code"
tail -c 1024 "$tmp/err"
"""
	var output: Array = []
	var command: PackedStringArray = prepare_shell(PackedStringArray(["-c", script, "check", path, str(seconds), "1" if extracted else "0"]))
	var shell_code: int = OS.execute("/bin/sh", command, output) if not command.is_empty() else -1
	var lines: PackedStringArray = str(output[0] if not output.is_empty() else "").split("\n")
	var code: int = int(lines[1]) if shell_code == 0 and lines.size() > 1 else 125
	var reason: String = "timeout" if code == 124 else ("exit code %d" % code if code != 0 else "missing marker")
	var tail: PackedStringArray = PackedStringArray()
	for line: String in lines.slice(2):
		if not line.strip_edges().is_empty():
			tail.append("[path redacted]" if line.contains("/") or line.contains("\\") or line.contains(":") else line.left(200))
	return {"ok": code == 0 and lines.size() > 0 and lines[0] == "marker", "reason": reason,
		"stderr": "\n".join(tail).right(512)}

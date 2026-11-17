extends SceneTree
## Helper that starts the new launcher after the old one has exited. SELF-CONTAINED: it is run from a copy
## outside the folder being replaced, with the same Godot runtime and no project, so it cannot use class_name types.
##
##   godot --headless --script <copy of this file> -- --root <updates folder> --wait-pid <pid>
##       --exe <new executable> [--arg <new argument>]... --old-exe <old executable> [--old-arg <old argument>]...
##
## 1. wait (at most 30 s) until the old launcher's process has ended;
## 2. check the selected version is verified, then start the new launcher;
## 3. if the old launcher never exited, change nothing but the pointer: restore the previous version;
##    if the new one cannot be started, restore the pointer and start the old launcher again.
## It makes no network request and deletes nothing.

const WAIT_LIMIT: float = 30.0

var _root: String = ""
var _pid: int = 0
var _exe: String = ""
var _args: PackedStringArray = PackedStringArray()
var _old_exe: String = ""
var _old_args: PackedStringArray = PackedStringArray()
var _waited: float = 0.0


func _initialize() -> void:
	var arguments: PackedStringArray = OS.get_cmdline_user_args()
	var index: int = 0
	while index + 1 < arguments.size():
		var value: String = arguments[index + 1]
		match arguments[index]:
			"--root":
				_root = value
			"--wait-pid":
				_pid = int(value)
			"--exe":
				_exe = value
			"--arg":
				_args.append(value)
			"--old-exe":
				_old_exe = value
			"--old-arg":
				_old_args.append(value)
		index += 2


func _process(delta: float) -> bool:
	_waited += delta
	if _pid > 0 and OS.is_process_running(_pid):
		if _waited < WAIT_LIMIT:
			return false
		_restore_pointer()
		return true
	if _selected_is_verified() and not _exe.is_empty() and OS.create_process(_exe, _args) > 0:
		return true
	_restore_pointer()
	if not _old_exe.is_empty():
		OS.create_process(_old_exe, _old_args)
	return true


func _selected_is_verified() -> bool:
	var document: Dictionary = _read(_root.path_join("current.json"))
	var version: String = str(document.get("version", ""))
	return not version.is_empty() and FileAccess.file_exists(_root.path_join("versions").path_join(version).path_join(".verified"))


func _restore_pointer() -> void:
	var previous: String = FileAccess.get_file_as_string(_root.path_join("previous.json"))
	if previous.is_empty():
		return
	var temp: String = _root.path_join("current.json.tmp")
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(previous)
	file.close()
	var renamed: Error = DirAccess.rename_absolute(temp, _root.path_join("current.json"))
	if renamed != OK:
		print("eawr-updater: pointer restore failed: Error %d (%s)" % [renamed, error_string(renamed)])


func _read(path: String) -> Dictionary:
	var json: JSON = JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	return json.data

class_name ExternalOpen
extends RefCounted
## Hands a file to the player's own programs: the one chosen in Preferences ("Edit files with"), else the system's
## default for the file. Only copies the launcher made are passed here, never a Workshop or game file.

const SETTING: String = "edit_files_with"
const COPIES_DIR: String = "user://file-copies"

## Tests replace these; (path) -> Error and (program, path) -> process id.
var shell_open: Callable = OS.shell_open
var start: Callable = func(program: String, path: String) -> int:
	return OS.create_process(program, [path])
var copies_dir: String = COPIES_DIR

var _next: int = 0


## "" for the system's default, else the program's path.
static func program(settings: LayerNames) -> String:
	var value: Variant = settings.setting(SETTING)
	return str(value) if value is String else ""


## Opens a file or folder with the system's default program.
func open(path: String) -> bool:
	var error: int = shell_open.call(path)
	return error == OK


## Opens a file for editing in the chosen program.
func edit(path: String, settings: LayerNames) -> bool:
	var chosen: String = program(settings)
	if chosen.is_empty():
		return open(path)
	var process: int = start.call(chosen, path)
	return process > 0


## Writes a temporary copy that keeps the file's name, and returns its absolute path ("" when it failed).
func temporary(file_name: String, bytes: PackedByteArray) -> String:
	_next += 1
	var folder: String = copies_dir.path_join("%d-%d" % [Time.get_ticks_usec(), _next])
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return ""
	var path: String = folder.path_join(file_name.get_file().validate_filename())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_buffer(bytes)
	file.close()
	return ProjectSettings.globalize_path(path)


## Removes the copies of earlier sessions; one a program still holds stays until a later start.
func clear() -> void:
	if not DirAccess.dir_exists_absolute(copies_dir):
		return
	for folder: String in DirAccess.get_directories_at(copies_dir):
		var inside: String = copies_dir.path_join(folder)
		for file_name: String in DirAccess.get_files_at(inside):
			DirAccess.remove_absolute(inside.path_join(file_name))
		DirAccess.remove_absolute(inside)

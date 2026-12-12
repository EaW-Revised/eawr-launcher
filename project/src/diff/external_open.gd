class_name ExternalOpen
extends RefCounted
## Hands copies of mod files to the player's own programs. The files come from third-party mods, so none is ever run
## or opened by its own file association (a .bat, .js or .lua would execute):
## - "Edit files with" a program chosen in Preferences gets the file as its argument;
## - otherwise only plain data files open, in the system's text editor named explicitly;
## - only the sound types below go to the system's player.
## Everything else is reached by opening the folder that holds it.

const SETTING: String = "edit_files_with"
const COPIES_DIR: String = "user://file-copies"
const TEXT_TYPES: PackedStringArray = ["lua", "xml", "txt", "rc", "ini", "cfg", "json", "csv"]
const SOUND_TYPES: PackedStringArray = ["wav", "mp3", "ogg"]

## Tests replace these four: (path) -> Error, (program, arguments) -> process id, () -> the text editor's command
## (program, then leading arguments; empty when the system names none) and (path) -> whether it is a folder.
var shell_open: Callable = OS.shell_open
var start: Callable = func(program: String, arguments: PackedStringArray) -> int:
	return OS.create_process(program, arguments)
var text_editor: Callable = system_text_editor
var folder_exists: Callable = DirAccess.dir_exists_absolute
var copies_dir: String = COPIES_DIR

var _next: int = 0


## "" when none is chosen, else the program's path.
static func program(settings: LayerNames) -> String:
	var value: Variant = settings.setting(SETTING)
	return str(value) if value is String else ""


## Whether `edit` can open this file at all.
static func editable(path: String, settings: LayerNames) -> bool:
	return not program(settings).is_empty() or TEXT_TYPES.has(path.get_extension().to_lower())


static func system_text_editor() -> PackedStringArray:
	if OS.get_name() == "Windows":
		return PackedStringArray([OS.get_environment("SystemRoot").path_join("System32/notepad.exe")])
	if OS.get_name() == HostPlatform.MACOS:
		return PackedStringArray(["/usr/bin/open", "-t"])
	var output: Array = []
	if OS.execute("xdg-mime", ["query", "default", "text/plain"], output) != 0 or output.is_empty():
		return PackedStringArray()
	var entry: String = str(output[0]).strip_edges()
	return PackedStringArray() if entry.is_empty() else PackedStringArray(["gtk-launch", entry])


## Opens a folder in the file manager. The trailing slash keeps it from being taken for a file of a similar name.
func open_folder(path: String) -> bool:
	if folder_exists.call(path) != true:
		return false
	var error: int = shell_open.call(path.trim_suffix("/").trim_suffix("\\") + "/")
	return error == OK


## Opens a file for editing; false when it may not or cannot be opened.
func edit(path: String, settings: LayerNames) -> bool:
	if not editable(path, settings):
		return false
	var command: PackedStringArray = PackedStringArray([program(settings)])
	if command[0].is_empty():
		command = text_editor.call()
	if command.is_empty():
		return false
	var arguments: PackedStringArray = command.slice(1)
	# Notepad reads a forward slash as the start of a switch.
	arguments.append(path.replace("/", "\\") if OS.get_name() == "Windows" else path)
	var process: int = start.call(command[0], arguments)
	return process > 0


## Plays a sound with the system's player; refuses every other kind of file.
func play(path: String) -> bool:
	if not SOUND_TYPES.has(path.get_extension().to_lower()):
		return false
	var error: int = shell_open.call(path)
	return error == OK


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

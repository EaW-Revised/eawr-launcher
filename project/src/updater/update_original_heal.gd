class_name UpdateOriginalHeal
extends RefCounted
## Self-heal of an install that is already split (issue #96): an older launcher in the original player folder never
## reads the version pointer. The running, confirmed version points that folder's start scene at a hand-over stub
## (res://handover/), so every start through it ends in the selected version.
## Only a folder that passes the identity checks is touched; only project.godot's start scene line changes (a backup
## stays next to it) and a "handover" folder is added. Any failure leaves the folder exactly as it was.

const STUB_FOLDER: String = "handover"
const BACKUP: String = "project.godot.before-handover"
const MAIN_LINE: String = "run/main_scene=\"res://main.tscn\""
const STUB_LINE: String = "run/main_scene=\"res://handover/handover_stub.tscn\""
const STUB_FILES: Array[String] = ["handover_stub.gd", "handover_stub.tscn"]
const HELPER_SOURCE: String = "res://src/updater/apply_update_helper.gd"
const START_PATTERN: String = r"starting (.+)[\\/](Godot[^\\/\r\n]*\.exe)\s*$"


## Heals the original folders the native launcher log names. Returns the healed folders.
## Runs only for the confirmed, selected version: any other start leaves every folder alone.
static func run(store: UpdateStore, running_root: String) -> PackedStringArray:
	var healed: PackedStringArray = PackedStringArray()
	var running: String = store.running_version(running_root)
	if running.is_empty() or not store.pending_confirm().is_empty() or str(store.read_pointer("current.json").get("version", "")) != running:
		return healed
	var user_data: String = store.root.get_base_dir()
	for folder: String in candidates(user_data.path_join("launcher").path_join("launcher.log"), store.versions_dir()):
		if folder != running_root.replace("\\", "/").trim_suffix("/") and heal_folder(folder):
			healed.append(folder)
	return healed


## Player folders the native launcher started the engine from, newest line last, never a managed folder.
static func candidates(log_path: String, versions_dir: String) -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	var expression: RegEx = RegEx.create_from_string(START_PATTERN)
	var managed: String = versions_dir.replace("\\", "/").trim_suffix("/") + "/"
	for line: String in FileAccess.get_file_as_string(log_path).split("\n"):
		var hit: RegExMatch = expression.search(line)
		if hit == null:
			continue
		var folder: String = hit.get_string(1).replace("\\", "/")
		if folder.get_file().to_lower() == "godot":
			folder = folder.get_base_dir()
		if folder.begins_with(managed) or found.has(folder) or not is_player_folder(folder):
			continue
		found.append(folder)
	return found


static func is_player_folder(folder: String) -> bool:
	for name: String in ["EAWR.exe", "EAWR Mods.exe", "launcher/project.godot", "launcher/main.tscn"]:
		if not FileAccess.file_exists(folder.path_join(name)):
			return false
	return FileAccess.get_file_as_string(folder.path_join("launcher/project.godot")).contains("config/name=\"EAWR Mods\"")


## True when the folder's start scene is the stub afterwards (also when it already was).
static func heal_folder(folder: String) -> bool:
	var launcher: String = folder.path_join("launcher")
	var project: String = launcher.path_join("project.godot")
	var text: String = FileAccess.get_file_as_string(project)
	var healed: bool = text.contains(STUB_LINE)
	if not healed and not text.contains(MAIN_LINE):
		return false
	var stub_dir: String = launcher.path_join(STUB_FOLDER)
	if DirAccess.make_dir_recursive_absolute(stub_dir) != OK:
		return false
	for name: String in STUB_FILES:
		if not _copy("res://handover/" + name, stub_dir.path_join(name)):
			return false
	if not _copy(HELPER_SOURCE, stub_dir.path_join("apply_update_helper.gd")):
		return false
	if healed:
		return true
	var backup: String = launcher.path_join(BACKUP)
	if not FileAccess.file_exists(backup) and DirAccess.copy_absolute(project, backup) != OK:
		return false
	return _write(project, text.replace(MAIN_LINE, STUB_LINE))


static func _copy(source: String, destination: String) -> bool:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(source)
	if bytes.is_empty():
		return false
	if FileAccess.file_exists(destination) and FileAccess.get_file_as_bytes(destination) == bytes:
		return true
	var file: FileAccess = FileAccess.open(destination, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	return FileAccess.get_file_as_bytes(destination) == bytes


static func _write(path: String, text: String) -> bool:
	var temp: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	if DirAccess.rename_absolute(temp, path) != OK:
		DirAccess.remove_absolute(temp)
		return false
	return true

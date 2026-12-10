class_name UpdateOriginalHeal
extends RefCounted
## Self-heal of an install that is already split (issue #96): an older launcher in the original player folder never
## reads the version pointer. The running, confirmed version points that folder's start scene at a hand-over stub
## (res://handover/), so every start through it ends in the selected version.
## Only the one folder that started the update is touched, and only when it passes the identity checks; only
## project.godot's start scene line changes (a backup stays next to it), a "handover" folder is added, and the old
## starter and its owned desktop shortcut migrate after the selected version confirms. A failed or short project write
## leaves project.godot as it was. A folder holding launcher/handover.off is never touched.

const STUB_FOLDER: String = "handover"
const BACKUP: String = "project.godot.before-handover"
const MAIN_LINE: String = "run/main_scene=\"res://main.tscn\""
const STUB_LINE: String = "run/main_scene=\"res://handover/handover_stub.tscn\""
const STUB_FILES: Array[String] = ["handover_stub.gd", "handover_stub.tscn"]
const HELPER_SOURCE: String = "res://src/updater/apply_update_helper.gd"
const OPT_OUT: String = "handover.off"
const START_PATTERN: String = r"starting (.+)[\\/](Godot[^\\/\r\n]*\.exe)\s*$"


## Heals the ONE original folder this update replaced. `fresh` is true on the first start of the selected version
## (the start that confirmed it); that start reads the folder from `log_path`, the native launcher log of THIS session
## (the folder that holds next-action.json; the update restart keeps the same user-data folder, so the log still has
## the old session's "starting <folder>/godot/..." line). The folder is remembered in state.json and healed; a failed
## write is retried on the next managed start, a folder that is not ours is dropped.
## Runs only for the confirmed, selected version: any other start leaves every folder alone.
static func run(store: UpdateStore, running_root: String, log_path: String = "", fresh: bool = false) -> PackedStringArray:
	var healed: PackedStringArray = PackedStringArray()
	var running: String = store.running_version(running_root)
	if running.is_empty() or not store.pending_confirm().is_empty() or str(store.read_pointer("current.json").get("version", "")) != running:
		return healed
	if not log_path.is_empty():
		var direct: String = last_original(log_path, store.versions_dir())
		if not direct.is_empty() and (fresh or _needs_migration(direct)):
			store.set_original_folder(direct)
			store.set_heal_target(direct)
	if store.heal_target().is_empty():
		var original: String = store.original_folder()
		if not _needs_migration(original) and not log_path.is_empty():
			original = previous_healed_original(log_path, store.versions_dir())
		if _needs_migration(original):
			store.set_original_folder(original)
			store.set_heal_target(original)
	var folder: String = store.heal_target()
	if folder.is_empty():
		return healed
	var result: int = Result.REFUSED if folder == running_root.replace("\\", "/").trim_suffix("/") else heal_folder(folder)
	if result == Result.HEALED and not _migrate_entry(folder, running_root):
		result = Result.RETRY
	if result != Result.RETRY:
		store.set_heal_target("")
	if result == Result.HEALED:
		healed.append(folder)
	return healed


enum Result { HEALED, REFUSED, RETRY }

## Test seam: replaces the text write of _write (a short or failing write).
static var store_override: Callable = Callable()
static var shortcut_override: Callable = Callable()


## The folders of the native launcher log's "starting <folder>/godot/<engine>" lines, in log order.
static func logged_folders(log_path: String) -> PackedStringArray:
	var starts: PackedStringArray = PackedStringArray()
	if not FileAccess.file_exists(log_path):
		return starts
	var expression: RegEx = RegEx.create_from_string(START_PATTERN)
	for line: String in FileAccess.get_file_as_string(log_path).split("\n"):
		var hit: RegExMatch = expression.search(line)
		if hit != null:
			var folder: String = hit.get_string(1).replace("\\", "/")
			starts.append(folder.get_base_dir() if folder.get_file().to_lower() == "godot" else folder)
	return starts


## The player folder of the start line directly before THIS session's own start line (the last line of the log); ""
## when that line is not a player folder, or this session's own line is not a managed one. Older lines are never used:
## a managed-to-managed update has a managed line there and heals nothing.
static func last_original(log_path: String, versions_dir: String) -> String:
	var starts: PackedStringArray = logged_folders(log_path)
	var managed: String = versions_dir.replace("\\", "/").trim_suffix("/").to_lower() + "/"
	if starts.size() < 2 or not starts[starts.size() - 1].to_lower().begins_with(managed):
		return ""
	var previous: String = starts[starts.size() - 2]
	return previous if not previous.to_lower().begins_with(managed) and is_player_folder(previous) else ""


## For an older already-managed install, follow only the contiguous managed suffix back to its nearest original.
## The original must already carry our handover and backup; never skip an unrelated intervening folder.
static func previous_healed_original(log_path: String, versions_dir: String) -> String:
	var starts: PackedStringArray = logged_folders(log_path)
	var managed: String = versions_dir.replace("\\", "/").trim_suffix("/").to_lower() + "/"
	if starts.size() < 3 or not starts[starts.size() - 1].to_lower().begins_with(managed) \
			or not starts[starts.size() - 2].to_lower().begins_with(managed):
		return ""
	for index: int in range(starts.size() - 3, -1, -1):
		var candidate: String = starts[index]
		if not candidate.to_lower().begins_with(managed):
			return candidate if _needs_migration(candidate) else ""
	return ""


## Gives a healed folder its own start scene back, from the backup the heal kept. False when the folder is not a
## healed one or the write failed.
static func restore(folder: String) -> bool:
	var launcher: String = folder.path_join("launcher")
	var project: String = launcher.path_join("project.godot")
	var backup: String = launcher.path_join(BACKUP)
	if not FileAccess.file_exists(backup) or not FileAccess.file_exists(project) \
			or not FileAccess.get_file_as_string(project).contains(STUB_LINE):
		return false
	var original: String = FileAccess.get_file_as_string(backup)
	return original.contains(MAIN_LINE) and _write(project, original)


## A remembered or recovered folder must still be a healed install with its old entry point.
static func _needs_migration(folder: String) -> bool:
	if folder.is_empty() or not is_player_folder(folder) or not FileAccess.file_exists(folder.path_join("EAWR Mods.exe")):
		return false
	var launcher: String = folder.path_join("launcher")
	return not FileAccess.file_exists(launcher.path_join(OPT_OUT)) \
		and FileAccess.file_exists(launcher.path_join(BACKUP)) \
		and FileAccess.file_exists(launcher.path_join(STUB_FOLDER).path_join("handover_stub.tscn")) \
		and FileAccess.get_file_as_string(launcher.path_join("project.godot")).contains(STUB_LINE)


static func is_player_folder(folder: String) -> bool:
	for name: String in ["EAWR.exe", "launcher/project.godot", "launcher/main.tscn"]:
		if not FileAccess.file_exists(folder.path_join(name)):
			return false
	if not FileAccess.file_exists(folder.path_join("EAWR Mods.exe")) and not FileAccess.file_exists(folder.path_join("Revised Launcher.exe")):
		return false
	var project: String = FileAccess.get_file_as_string(folder.path_join("launcher/project.godot"))
	return project.contains("config/name=\"EAWR Mods\"") or project.contains("config/name=\"Revised Launcher\"")


## Copy the confirmed version's entry point before retiring the old one. Failure is retried.
static func _migrate_entry(folder: String, running_root: String) -> bool:
	var old: String = folder.path_join("EAWR Mods.exe")
	if not FileAccess.file_exists(old):
		return true
	var target: String = folder.path_join("Revised Launcher.exe")
	var source: String = running_root.path_join("Revised Launcher.exe")
	if FileAccess.file_exists(target) and FileAccess.get_file_as_bytes(target) != FileAccess.get_file_as_bytes(source):
		return false
	if not _copy(source, target):
		return false
	if shortcut_override.is_valid():
		if not shortcut_override.call(target):
			return false
	elif not UpdateApply.migrate_shortcut(target):
		return false
	return DirAccess.remove_absolute(old) == OK



## HEALED when the folder's start scene is the stub afterwards (also when it already was), REFUSED when the folder
## is not ours or opted out (launcher/handover.off), RETRY when a write failed. On a failure the project.godot is
## exactly as it was; copied stub files and a backup may remain (harmless: nothing starts them).
static func heal_folder(folder: String) -> int:
	var launcher: String = folder.path_join("launcher")
	var project: String = launcher.path_join("project.godot")
	if not is_player_folder(folder) or FileAccess.file_exists(launcher.path_join(OPT_OUT)):
		return Result.REFUSED
	var text: String = FileAccess.get_file_as_string(project)
	var healed: bool = text.contains(STUB_LINE)
	if not healed and not text.contains(MAIN_LINE):
		return Result.REFUSED
	var stub_dir: String = launcher.path_join(STUB_FOLDER)
	if DirAccess.make_dir_recursive_absolute(stub_dir) != OK:
		return Result.RETRY
	for name: String in STUB_FILES:
		if not _copy("res://handover/" + name, stub_dir.path_join(name)):
			return Result.RETRY
	if not _copy(HELPER_SOURCE, stub_dir.path_join("apply_update_helper.gd")):
		return Result.RETRY
	if healed:
		return Result.HEALED
	# The backup is the file as it is now (an unzip over a healed folder brings the original back; the backup follows).
	var backup: String = launcher.path_join(BACKUP)
	if DirAccess.copy_absolute(project, backup) != OK or FileAccess.get_file_as_bytes(backup) != FileAccess.get_file_as_bytes(project):
		return Result.RETRY
	return Result.HEALED if _write(project, text.replace(MAIN_LINE, STUB_LINE)) else Result.RETRY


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


## Temp file in the same folder, read back, then renamed over the target. Any failure removes the temp file and
## leaves `path` untouched.
static func _write(path: String, text: String) -> bool:
	var temp: String = path + ".tmp"
	var expected: PackedByteArray = text.to_utf8_buffer()
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	var stored: bool = false
	if store_override.is_valid():
		var answer: Variant = store_override.call(file, text)
		stored = answer is bool and answer
	else:
		stored = file.store_string(text)
	file.close()
	if not stored or FileAccess.get_file_as_bytes(temp) != expected or DirAccess.rename_absolute(temp, path) != OK:
		DirAccess.remove_absolute(temp)
		return false
	return true

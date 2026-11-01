class_name UpdateStore
extends RefCounted
## The on-disk layout of installed versions and the pointer that selects one:
##   <root>/versions/<version>/    complete, verified player folders (each holds a ".verified" marker)
##   <root>/current.json           the selected version; <root>/previous.json is N-1
##   <root>/state.json             journal, pending-confirm flag, highest accepted version per channel
##   <root>/staging/               downloads and extraction in progress
## Switching is replacing one small file; no directory is ever renamed over another, and nothing is
## deleted by a switch. Every read validates the pointer, so a torn or hostile file selects nothing.

const VERIFIED: String = ".verified"

var root: String


func _init(root_dir: String) -> void:
	root = root_dir.trim_suffix("/")


func versions_dir() -> String:
	return root.path_join("versions")


func staging_dir() -> String:
	return root.path_join("staging")


func version_dir(version: String) -> String:
	return versions_dir().path_join(version)


func is_verified(version: String) -> bool:
	return UpdateRules.is_safe_name(version) and FileAccess.file_exists(version_dir(version).path_join(VERIFIED))


func installed_versions() -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	for name: String in DirAccess.get_directories_at(versions_dir()):
		if is_verified(name):
			found.append(name)
	return found


## Marks a fully extracted and verified folder as selectable.
func mark_verified(version: String, manifest_sha256: String) -> bool:
	if not UpdateRules.is_safe_name(version):
		return false
	return UpdateJsonFile.write(version_dir(version).path_join(VERIFIED), {"manifest_sha256": manifest_sha256})


## The valid pointer file content ({"version", "build_id"}) or {} when the file is missing, torn or unsafe.
func read_pointer(file_name: String) -> Dictionary:
	var document: Dictionary = UpdateJsonFile.read(root.path_join(file_name))
	var version: String = str(document.get("version", ""))
	if not is_verified(version):
		return {}
	return {"version": version, "build_id": str(document.get("build_id", ""))}


## The version to run: current, else previous, else the newest verified folder. "note" says when it fell back.
func resolve() -> Dictionary:
	var current: Dictionary = read_pointer("current.json")
	if not current.is_empty():
		current["note"] = ""
		return current
	var previous: Dictionary = read_pointer("previous.json")
	if not previous.is_empty():
		previous["note"] = "The last update did not complete; running version %s." % previous["version"]
		return previous
	var newest: String = ""
	for name: String in installed_versions():
		if newest.is_empty() or UpdateVersion.compare(name, newest) > 0:
			newest = name
	if newest.is_empty():
		return {}
	return {"version": newest, "build_id": "", "note": "The version pointer was missing; running version %s." % newest}


## Makes `version` current and the old current the previous one. Fails (nothing changed) unless verified.
func activate(version: String, build_id: String) -> bool:
	if not is_verified(version):
		return false
	var old: Dictionary = read_pointer("current.json")
	if not old.is_empty() and str(old["version"]) == version:
		return true
	var state: Dictionary = read_state()
	state["journal"] = {"op": "switch", "from": str(old.get("version", "")), "to": version}
	if not write_state(state):
		return false
	if not old.is_empty() and not UpdateJsonFile.write(root.path_join("previous.json"), old):
		return false
	if not UpdateJsonFile.write(root.path_join("current.json"), {"version": version, "build_id": build_id}):
		return false
	state["journal"] = {}
	state["pending_confirm"] = version
	return write_state(state)


## Swaps current and previous. False when there is no previous version.
func rollback() -> bool:
	var current: Dictionary = read_pointer("current.json")
	var previous: Dictionary = read_pointer("previous.json")
	if previous.is_empty():
		return false
	var state: Dictionary = read_state()
	state["journal"] = {"op": "rollback", "from": str(current.get("version", "")), "to": str(previous["version"])}
	if not write_state(state):
		return false
	if not UpdateJsonFile.write(root.path_join("current.json"), previous):
		return false
	if not current.is_empty() and not UpdateJsonFile.write(root.path_join("previous.json"), current):
		return false
	state["journal"] = {}
	state["pending_confirm"] = ""
	return write_state(state)


## The new version reached its main screen: it is no longer on probation.
func confirm(version: String) -> void:
	var state: Dictionary = read_state()
	if str(state.get("pending_confirm", "")) == version:
		state["pending_confirm"] = ""
		state["handoff_tries"] = 0
		write_state(state)


## The managed version a player folder is, or "" when the folder is not under versions/ (a portable install).
func running_version(player_root: String) -> String:
	var folder: String = player_root.replace("\\", "/").trim_suffix("/")
	if folder.get_base_dir() != versions_dir().replace("\\", "/"):
		return ""
	var name: String = folder.get_file()
	return name if is_verified(name) else ""


## Counts hand-offs to a managed version that have not been confirmed yet; returns the new count.
func note_handoff() -> int:
	var state: Dictionary = read_state()
	var tries: int = UpdateData.integer(state.get("handoff_tries", 0)) + 1
	state["handoff_tries"] = tries
	write_state(state)
	return tries


func pending_confirm() -> String:
	return str(read_state().get("pending_confirm", ""))


func read_state() -> Dictionary:
	return UpdateJsonFile.read(root.path_join("state.json"))


func write_state(state: Dictionary) -> bool:
	return UpdateJsonFile.write(root.path_join("state.json"), state)


## Removes verified or leftover version folders other than current and previous (and `keep`). Returns the names.
## Only folders directly under versions/ with a safe name are touched.
func cleanup(keep: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	var keepers: PackedStringArray = keep.duplicate()
	for file_name: String in ["current.json", "previous.json"]:
		var pointer: Dictionary = read_pointer(file_name)
		if not pointer.is_empty():
			keepers.append(str(pointer["version"]))
	var removed: PackedStringArray = PackedStringArray()
	for name: String in DirAccess.get_directories_at(versions_dir()):
		if keepers.has(name) or not UpdateRules.is_safe_name(name):
			continue
		if remove_tree(version_dir(name)):
			removed.append(name)
	return removed


static func remove_tree(path: String) -> bool:
	if not DirAccess.dir_exists_absolute(path):
		return true
	for sub: String in DirAccess.get_directories_at(path):
		remove_tree(path.path_join(sub))
	for file_name: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	return DirAccess.remove_absolute(path) == OK

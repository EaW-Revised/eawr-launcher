class_name UpdateStore
extends RefCounted
## The on-disk layout of installed versions and the pointer that selects one:
##   <root>/versions/<version>/    complete, verified player folders (each holds a ".verified" marker, and ".confirmed"
##                                 once its launcher has reached the main screen)
##   <root>/current.json           the selected version; <root>/previous.json is N-1
##   <root>/state.json             journal, pending-confirm flag, hand-over tries, highest accepted version per channel
##   <root>/staging/               downloads and extraction in progress
## Switching is replacing one small file; no directory is ever renamed over another, and nothing is
## deleted by a switch. Every read validates the pointer, so a torn or hostile file selects nothing.

const VERIFIED: String = ".verified"
const CONFIRMED: String = ".confirmed"
## Above this total the log says so; the two kept versions are never removed to get under it.
const DISK_CAP_BYTES: int = 6 * 1024 * 1024 * 1024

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
	if not DirAccess.dir_exists_absolute(versions_dir()):
		return found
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


## This installed folder has come up at least once (a fresh extraction of the same version starts over).
func is_confirmed(version: String) -> bool:
	return is_verified(version) and FileAccess.file_exists(version_dir(version).path_join(CONFIRMED))


## The version to run: current, else previous, else the newest folder that has come up before (a version that is only
## downloaded waits for Install). "note" says when it fell back.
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
		if is_confirmed(name) and (newest.is_empty() or UpdateVersion.compare(name, newest) > 0):
			newest = name
	if newest.is_empty():
		return {}
	return {"version": newest, "build_id": "", "note": "The version pointer was missing; running version %s." % newest}


## The newest stable up to `ceiling` that has come up before, or {}. A stable that is only downloaded, or never
## started, is not one to fall back to; one above `ceiling` waits for Install.
func installed_stable(ceiling: String) -> Dictionary:
	var best: String = ""
	for name: String in installed_versions():
		if is_confirmed(name) and UpdateVersion.is_valid(name) and not UpdateVersion.is_prerelease(name) and UpdateVersion.compare(name, ceiling) <= 0 \
				and (best.is_empty() or UpdateVersion.compare(name, best) > 0):
			best = name
	return {} if best.is_empty() else {"version": best, "build_id": "", "note": ""}


## The ETag of this store's own cached release list (never another kit's, or a 304 would serve a stale list).
func listing_etag() -> String:
	return str(read_state().get("listing_etag", ""))


func set_listing_etag(value: String) -> void:
	var state: Dictionary = read_state()
	if str(state.get("listing_etag", "")) != value:
		state["listing_etag"] = value
		write_state(state)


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
	_forget_tries(state, version)
	return write_state(state)


## The new version reached its main screen: it is marked as one that works and is no longer on probation.
func confirm(version: String) -> void:
	if is_verified(version) and not is_confirmed(version):
		UpdateJsonFile.write(version_dir(version).path_join(CONFIRMED), {})
	var state: Dictionary = read_state()
	if str(state.get("pending_confirm", "")) == version:
		state["pending_confirm"] = ""
		_forget_tries(state, version)
		write_state(state)


## "handoff_tries" is the plain number that older launchers and the healed-folder stub count in; the per-version counts
## have their own key, which they leave alone.
static func _forget_tries(state: Dictionary, version: String) -> void:
	var tries: Dictionary = UpdateData.dict(state.get("version_tries"))
	tries.erase(version)
	state["version_tries"] = tries
	state["handoff_tries"] = 0


## The managed version a player folder is, or "" when the folder is not under versions/ (a portable install).
func running_version(player_root: String) -> String:
	var folder: String = player_root.replace("\\", "/").trim_suffix("/")
	if folder.get_base_dir() != versions_dir().replace("\\", "/"):
		return ""
	var name: String = folder.get_file()
	return name if is_verified(name) else ""


## The original player folder the selected version still has to heal ("" when none); kept in state.json.
func heal_target() -> String:
	return str(read_state().get("heal_folder", ""))


func set_heal_target(folder: String) -> void:
	var state: Dictionary = read_state()
	if str(state.get("heal_folder", "")) != folder:
		state["heal_folder"] = folder
		write_state(state)


## Last original folder that led to a managed update, retained after the pending heal finishes.
func original_folder() -> String:
	return str(read_state().get("original_folder", ""))


func set_original_folder(folder: String) -> void:
	var state: Dictionary = read_state()
	if str(state.get("original_folder", "")) != folder:
		state["original_folder"] = folder
		write_state(state)


## Counts the hand-offs to a version that has never come up; returns the new count. Install and a confirmed start
## begin again.
func note_handoff(version: String) -> int:
	var state: Dictionary = read_state()
	var all: Dictionary = UpdateData.dict(state.get("version_tries"))
	var tries: int = UpdateData.integer(all.get(version, 0)) + 1
	all[version] = tries
	state["version_tries"] = all
	write_state(state)
	return tries


func pending_confirm() -> String:
	return str(read_state().get("pending_confirm", ""))


func read_state() -> Dictionary:
	return UpdateJsonFile.read(root.path_join("state.json"))


func write_state(state: Dictionary) -> bool:
	if not root.is_empty():
		DirAccess.make_dir_recursive_absolute(root)
	return UpdateJsonFile.write(root.path_join("state.json"), state)


## Prunes old version folders: only current, previous (N-1), `keep` and verified folders newer than current
## (a downloaded update waiting to be installed) stay. Returns the removed names.
## Never deletes anything while an update is unconfirmed (the last good version must survive a failed start),
## and only folders the updater owns: verified version folders and "<valid version>.new" extraction leftovers.
## Other folders under versions/ are not ours and stay untouched. A disk cap only logs: current + N-1 stay.
func cleanup(keep: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	var removed: PackedStringArray = PackedStringArray()
	# Note: after a helper rollback pending_confirm stays set until the old version confirms, so pruning stays
	# off meanwhile. That is the safe direction, so it is left as is.
	if not pending_confirm().is_empty():
		return removed
	# A versions/ that is itself a link or junction points at folders the updater did not make: never prune through it.
	if is_link(versions_dir()):
		return removed
	var keepers: PackedStringArray = keep.duplicate()
	var current_version: String = ""
	for file_name: String in ["current.json", "previous.json"]:
		var pointer: Dictionary = read_pointer(file_name)
		if not pointer.is_empty():
			keepers.append(str(pointer["version"]))
			if file_name == "current.json":
				current_version = str(pointer["version"])
	if current_version.is_empty():
		return removed
	for name: String in DirAccess.get_directories_at(versions_dir()):
		if keepers.has(name) or not owns(name):
			continue
		if is_verified(name) and UpdateVersion.compare(name, current_version) > 0:
			continue
		var bytes: int = tree_size(version_dir(name))
		if remove_version_tree(version_dir(name)):
			removed.append(name)
			print("eawr-updater: removed old version %s (%d bytes)" % [name, bytes])
	var total: int = tree_size(versions_dir())
	if total > DISK_CAP_BYTES:
		print("eawr-updater: versions folder is %d bytes, over the %d byte cap; current + previous are kept" % [total, DISK_CAP_BYTES])
	return removed


## A folder the updater made: a verified version folder, or the "<version>.new" / "kit-<version>.new" leftover of an
## interrupted extraction.
func owns(name: String) -> bool:
	if not UpdateRules.is_safe_name(name):
		return false
	if is_verified(name):
		return true
	return name.ends_with(".new") and UpdateVersion.is_valid(name.trim_suffix(".new").trim_prefix(UpdateRules.KIT_PREFIX))


## Folder or file names in `path`, hidden ones too: a tree with one left in it cannot be removed (on Windows
## desktop.ini and the like, elsewhere every ".verified").
static func entries(path: String, folders: bool) -> PackedStringArray:
	var folder: DirAccess = DirAccess.open(path)
	if folder == null:
		return PackedStringArray()
	folder.include_hidden = true
	return folder.get_directories() if folders else folder.get_files()


static func tree_size(path: String) -> int:
	var total: int = 0
	for sub: String in entries(path, true):
		if is_link(path.path_join(sub)):
			continue
		total += tree_size(path.path_join(sub))
	for file_name: String in entries(path, false):
		var file: FileAccess = FileAccess.open(path.path_join(file_name), FileAccess.READ)
		if file != null:
			total += file.get_length()
	return total


## True when the entry is a symlink or a Windows junction/reparse point. When the folder cannot be opened to ask,
## the answer is "yes": an entry that cannot be classified is never walked into.
static func is_link(path: String) -> bool:
	var parent: DirAccess = DirAccess.open(path.get_base_dir())
	if parent == null:
		return true
	return parent.is_link(path.get_file())


## Deletes a folder tree. A link (symlink or junction) is removed itself and never entered, so nothing outside the tree
## is ever touched. Returns true when the path is gone.
static func remove_tree(path: String) -> bool:
	if is_link(path):
		return DirAccess.remove_absolute(path) == OK
	if not DirAccess.dir_exists_absolute(path):
		return true
	for sub: String in entries(path, true):
		remove_tree(path.path_join(sub))
	for file_name: String in entries(path, false):
		DirAccess.remove_absolute(path.path_join(file_name))
	return DirAccess.remove_absolute(path) == OK


## True only for a direct child of <root>/versions/ (no "..", not the folder itself).
func is_version_folder(path: String) -> bool:
	var folder: String = path.replace("\\", "/").simplify_path()
	if folder.contains("/../") or folder.ends_with("/.."):
		return false
	return folder.get_base_dir() == versions_dir().replace("\\", "/").simplify_path() and not folder.get_file().is_empty()


## remove_tree for the prune: refuses any path that is not a direct child of <root>/versions/.
func remove_version_tree(path: String) -> bool:
	if not is_version_folder(path):
		push_warning("eawr-updater: refused to remove a path outside the versions folder: " + path)
		return false
	return remove_tree(path)

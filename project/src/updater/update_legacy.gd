class_name UpdateLegacy
extends RefCounted
## Removes the one update store that launchers up to 0.2.6 kept in the user data folder and every kit on the PC shared
## (game#10141). The first start from outside it removes it, once nothing from it is running, and gives the folders the
## issue #96 heal pointed at it their own start scene back. Nothing else in user data is touched. It happens once: what
## an older launcher puts there afterwards is that launcher's own.

const REMOVING: String = "versions.removing"
const ITEMS: PackedStringArray = [REMOVING, "staging", "helper", "current.json", "previous.json", "state.json"]

## Test seam: replaces the running-program check.
static var in_use_override: Callable = Callable()


## The one-time step of a start: runs until it has succeeded, and is then recorded in the settings.
static func migrate(client: UpdateClient, player_root: String, log_path: String = "") -> void:
	if client.settings.shared_store_removed():
		return
	if run(client.legacy_root, client.store.root, player_root, log_path).get("busy") == false:
		client.settings.set_shared_store_removed()


## {} when this launcher may not touch the store (none on this OS, or it lives in it), {"busy": true} when something
## from it still runs, else {"busy": false, "freed": bytes, "restored": folders}.
static func run(shared: String, store_root: String, player_root: String, log_path: String = "") -> Dictionary:
	if shared.is_empty() or UpdateHome.within(store_root, shared) or UpdateHome.within(player_root, shared):
		return {}
	var versions: String = shared.path_join("versions")
	if not DirAccess.dir_exists_absolute(versions) and not _has_items(shared):
		return {"busy": false, "freed": 0, "restored": PackedStringArray()}
	var state: Dictionary = UpdateJsonFile.read(shared.path_join("state.json"))
	if DirAccess.dir_exists_absolute(versions):
		var removing: String = shared.path_join(REMOVING)
		if DirAccess.dir_exists_absolute(removing):
			UpdateStore.remove_tree(removing)
		# The rename is the gate: it fails while Windows holds the folder, and a half-removed version is never selectable.
		if _in_use(versions) or DirAccess.rename_absolute(versions, removing) != OK:
			print("eawr-updater: the old shared update store is in use; it is removed at a later start")
			return {"busy": true}
	var restored: PackedStringArray = PackedStringArray()
	for folder: String in _original_folders(state, log_path, player_root, shared):
		if UpdateOriginalHeal.restore(folder):
			restored.append(folder)
	var freed: int = 0
	for name: String in ITEMS:
		freed += _remove(shared.path_join(name))
	print("eawr-updater: removed the old shared update store, freed %d bytes; restored %d folder(s)" % [freed, restored.size()])
	return {"busy": false, "freed": freed, "restored": restored}


static func _has_items(shared: String) -> bool:
	for name: String in ITEMS:
		var path: String = shared.path_join(name)
		if DirAccess.dir_exists_absolute(path) or FileAccess.file_exists(path):
			return true
	return false


## Windows refuses to open a running program or a loaded library for writing.
static func _in_use(folder: String) -> bool:
	if in_use_override.is_valid():
		var answer: Variant = in_use_override.call(folder)
		return answer is bool and answer
	for sub: String in UpdateStore.entries(folder, true):
		if not UpdateStore.is_link(folder.path_join(sub)) and _in_use(folder.path_join(sub)):
			return true
	for file_name: String in UpdateStore.entries(folder, false):
		if file_name.get_extension().to_lower() in ["exe", "dll"]:
			var file: FileAccess = FileAccess.open(folder.path_join(file_name), FileAccess.READ_WRITE)
			if file == null:
				return true
			file.close()
	return false


## Every player folder that may have been healed: the ones the old store remembered, the ones the native launcher
## log shows as started, and the running one.
static func _original_folders(state: Dictionary, log_path: String, player_root: String, shared: String) -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	var candidates: PackedStringArray = PackedStringArray([str(state.get("original_folder", "")),
		str(state.get("heal_folder", "")), player_root])
	candidates.append_array(UpdateOriginalHeal.logged_folders(log_path))
	for candidate: String in candidates:
		var folder: String = candidate.replace("\\", "/").trim_suffix("/")
		if not folder.is_empty() and not found.has(folder) and not UpdateHome.within(folder, shared):
			found.append(folder)
	return found


## Removes one entry and returns the bytes it held. A link is removed itself and never entered.
static func _remove(path: String) -> int:
	var size: int = 0
	if DirAccess.dir_exists_absolute(path):
		if not UpdateStore.is_link(path):
			size = UpdateStore.tree_size(path)
		return size if UpdateStore.remove_tree(path) else 0
	if not FileAccess.file_exists(path):
		return 0
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file != null:
		size = file.get_length()
		file.close()
	return size if DirAccess.remove_absolute(path) == OK else 0

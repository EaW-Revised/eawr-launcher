class_name UpdateLegacy
extends RefCounted
## Removes the one update store that launchers up to 0.2.6 kept in the user data folder and every kit on the PC shared
## (game#10141). Each kit looks once, from outside that store: when the store holds nothing newer than the kit's release
## and nothing from it is running, it is removed, and the folders the issue #96 heal pointed at it get their own start
## scene back. A store with a newer version stays as it is. Nothing else in user data is touched.

## The key of a kit's state.json that records the look.
const CHECKED: String = "shared_store_checked"
const ITEMS: PackedStringArray = ["staging", "helper", "current.json", "previous.json", "state.json"]

## Test seam: replaces the running-program check.
static var in_use_override: Callable = Callable()


## The step of a start: tried until the store could be judged, then recorded in this kit's state.
static func migrate(client: UpdateClient, player_root: String, log_path: String = "") -> void:
	var state: Dictionary = client.store.read_state()
	if client.legacy_root.is_empty() or state.get(CHECKED) == true:
		return
	# The kit's own release, also when the version it handed over to is the one running.
	var release: String = str(state.get("kit_release", client.installed_version))
	var result: Dictionary = run(client.legacy_root, client.store.root, player_root, release, log_path)
	if result.is_empty() or result.get("busy") == true:
		return
	state = client.store.read_state()
	state[CHECKED] = true
	client.store.write_state(state)


## {} when this launcher may not judge the store (none on this OS, it lives in it, or its release is unknown),
## {"busy": true} when something from it still runs, {"kept": version} when it holds a newer one ({"kept": "link"} when
## its versions/ is a link or junction, {"kept": "chosen stable"} when the player went back into it), else
## {"freed": bytes, "restored": folders}.
static func run(shared: String, store_root: String, player_root: String, release: String, log_path: String = "") -> Dictionary:
	if shared.is_empty() or UpdateHome.within(store_root, shared) or UpdateHome.within(player_root, shared) \
			or release == "0.0.0" or not UpdateVersion.is_valid(release):
		return {}
	var old: UpdateStore = UpdateStore.new(shared)
	var versions: String = old.versions_dir()
	var present: bool = DirAccess.dir_exists_absolute(versions)
	# What lies behind a link is not this updater's to delete.
	if present and UpdateStore.is_link(versions):
		print("eawr-updater: older shared update store kept: its versions folder is a link")
		return {"kept": "link"}
	# The player went back from a preview (launcher#223): the folder's start scene follows this store.
	if old.read_state().has(UpdateDowngrade.MARKER):
		return {"kept": "chosen stable"}
	var newer: String = _newer_than(old, release)
	if not newer.is_empty():
		print("eawr-updater: older shared update store kept: it holds %s, newer than this kit" % newer)
		return {"kept": newer}
	if not present and not _has_items(shared):
		return {"freed": 0, "restored": PackedStringArray()}
	var state: Dictionary = old.read_state()
	var freed: int = 0
	if present:
		if _in_use(versions):
			return _busy()
		for name: String in UpdateStore.entries(versions, true):
			var bytes: int = _remove_version(old, name)
			if bytes < 0:
				return _busy()
			freed += bytes
	var restored: PackedStringArray = PackedStringArray()
	for folder: String in _original_folders(state, log_path, player_root, shared):
		if UpdateOriginalHeal.restore(folder):
			restored.append(folder)
	# The pointers and the rest go only with an emptied versions/: a folder that is not ours keeps them.
	if UpdateStore.entries(versions, true).is_empty() and UpdateStore.entries(versions, false).is_empty():
		freed += _remove(versions)
		for name: String in ITEMS:
			freed += _remove(shared.path_join(name))
	print("eawr-updater: removed the old shared update store, freed %d bytes; restored %d folder(s)" % [freed, restored.size()])
	return {"freed": freed, "restored": restored}


static func _busy() -> Dictionary:
	print("eawr-updater: the old shared update store is in use; it is removed at a later start")
	return {"busy": true}


## An installed version newer than `release`, or "". A private kit compares by the version in its tag; a name that
## cannot be compared counts as newer.
static func _newer_than(old: UpdateStore, release: String) -> String:
	for name: String in old.installed_versions():
		var version: String = name.trim_suffix(".new").trim_prefix(UpdateRules.KIT_PREFIX)
		if not UpdateVersion.is_valid(version) or UpdateVersion.compare(version, release) > 0:
			return name
	return ""


## Removes one version folder of the updater (UpdateStore.owns) and returns its bytes; 0 for a folder that is not
## ours, -1 when it could not be removed.
static func _remove_version(old: UpdateStore, name: String) -> int:
	if not old.owns(name):
		return 0
	var folder: String = old.versions_dir().path_join(name)
	if UpdateStore.is_link(folder):
		return 0 if UpdateStore.remove_tree(folder) else -1
	if not name.ends_with(".new"):
		# The rename fails while Windows holds the folder; without its marker a half-removed one is never selected.
		var doomed: String = folder + ".new"
		UpdateStore.remove_tree(doomed)
		if DirAccess.rename_absolute(folder, doomed) != OK:
			return -1
		folder = doomed
		DirAccess.remove_absolute(folder.path_join(UpdateStore.VERIFIED))
	var size: int = UpdateStore.tree_size(folder)
	return size if UpdateStore.remove_tree(folder) else -1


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

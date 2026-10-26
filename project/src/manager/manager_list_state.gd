class_name ManagerListState
extends RefCounted
## Manager-only JSON sidecar. The service is the sole profile writer and authority on active order.

var directory: String = "user://launcher/modlists"


func file_path(id: String) -> String:
	# IDs are service input; hash them so they can never escape the manager directory.
	return directory.path_join(id.sha256_text() + ".json")


func read(profile: Dictionary) -> Dictionary:
	var path: String = file_path(str(profile.get("id", "")))
	if not FileAccess.file_exists(path):
		return profile.duplicate(true)
	var saved: Dictionary = ManagerState.object(JSON.parse_string(FileAccess.get_file_as_string(path)))
	return reconcile(profile, saved)


static func reconcile(profile: Dictionary, saved: Dictionary) -> Dictionary:
	var result: Dictionary = profile.duplicate(true)
	var active: Array[Dictionary] = ManagerState.rows(profile.get("layers"))
	var entries: Array[Dictionary] = ManagerState.rows(saved.get("entries")).duplicate(true)
	var active_keys: PackedStringArray = PackedStringArray()
	for layer: Dictionary in active:
		active_keys.append(str(layer.get("key", "")))
	var disabled_groups: Dictionary = {}
	var pending: Array[Dictionary] = []
	var enabled_info: Dictionary = {}
	for entry: Dictionary in entries:
		var key: String = str(entry.get("key", ""))
		if active_keys.has(key):
			enabled_info[key] = entry
			if not pending.is_empty():
				disabled_groups[key] = pending
				pending = []
		else:
			entry["enabled"] = false
			pending.append(entry)
	var merged: Array[Dictionary] = []
	for layer: Dictionary in active:
		var key: String = str(layer.get("key", ""))
		merged.append_array(ManagerState.rows(disabled_groups.get(key)))
		var entry: Dictionary = ManagerState.object(enabled_info.get(key)).duplicate(true)
		entry.merge(layer, true)
		entry["enabled"] = true
		entry["unmanaged"] = false
		merged.append(entry)
	merged.append_array(pending)
	result["layers"] = merged
	result["separators"] = saved.get("separators", profile.get("separators", []))
	result["collapsed"] = saved.get("collapsed", {})
	return result


func write(profile: Dictionary, _active: Array[Dictionary]) -> Error:
	var error: Error = DirAccess.make_dir_recursive_absolute(directory)
	if error != OK:
		return error
	var path: String = file_path(str(profile.get("id", "")))
	var file: FileAccess = FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify({"entries": profile.get("layers", []),
		"separators": profile.get("separators", []), "collapsed": profile.get("collapsed", {})}))
	file.flush()
	error = file.get_error()
	file.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(path + ".tmp", path)


func remove(id: String) -> Error:
	var path: String = file_path(id)
	return DirAccess.remove_absolute(path) if FileAccess.file_exists(path) else OK


static func active_layers(profile: Dictionary) -> Array[Dictionary]:
	var active: Array[Dictionary] = []
	for entry: Dictionary in ManagerState.rows(profile.get("layers")):
		if entry.get("enabled", true) == true and entry.get("unmanaged", false) != true:
			var layer: Dictionary = entry.duplicate(true)
			layer.erase("enabled")
			layer.erase("unmanaged")
			active.append(layer)
	return active

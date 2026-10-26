class_name ManagerListState
extends RefCounted
## Manager-only JSON sidecar. The service is the sole profile writer and authority on active order.

var warning: String = ""
var directory: String = "user://launcher/modlists"


func file_path(id: String) -> String:
	# IDs are service input; hash them so they can never escape the manager directory.
	return directory.path_join(id.sha256_text() + ".json")


func read(profile: Dictionary) -> Dictionary:
	var path: String = file_path(str(profile.get("id", "")))
	if not FileAccess.file_exists(path):
		return presentation(profile.duplicate(true))
	var document: JSON = JSON.new()
	var parsed: Variant = document.data if document.parse(FileAccess.get_file_as_string(path)) == OK else null
	if not parsed is Dictionary or not valid_document(ManagerState.object(parsed)):
		var bad: String = path + ".bad"
		if FileAccess.file_exists(bad):
			bad += "-" + str(Time.get_ticks_usec())
		var error: Error = DirAccess.rename_absolute(path, bad)
		warning = "Corrupt manager list: " + ("kept aside as " + bad if error == OK else "could not preserve the bad file; export changes before saving")
		return presentation(profile.duplicate(true))
	return reconcile(profile, ManagerState.object(parsed))


static func valid_document(saved: Dictionary) -> bool:
	if not saved.get("entries") is Array or not saved.get("separators") is Array or not saved.get("collapsed", {}) is Dictionary:
		return false
	var entries: Array = saved["entries"]
	for entry: Variant in entries:
		if not entry is Dictionary or not ManagerState.object(entry).get("key") is String:
			return false
	var separators: Array = saved["separators"]
	for separator: Variant in separators:
		if not separator is Dictionary or not ManagerState.object(separator).has("before"):
			return false
	return true


static func new_separator_id() -> String:
	return Crypto.new().generate_random_bytes(12).hex_encode()


static func presentation(profile: Dictionary) -> Dictionary:
	var separators: Array[Dictionary] = ManagerState.rows(profile.get("separators")).duplicate(true)
	var old: Dictionary = ManagerState.object(profile.get("collapsed"))
	var collapsed: Dictionary = {}
	var ids: Dictionary = {}
	for index: int in separators.size():
		var id: String = str(separators[index].get("id", ""))
		if id.is_empty() or ids.has(id):
			id = new_separator_id()
		ids[id] = true
		separators[index]["id"] = id
		collapsed[id] = old.get(id, old.get(str(index), false)) == true
	profile["separators"] = separators
	profile["collapsed"] = collapsed
	return profile


func take_warning() -> String:
	var message: String = warning
	warning = ""
	return message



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
	return presentation(result)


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

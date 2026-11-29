class_name ChainParents
extends RefCounted
## Which mods a mod is a patch of, as far as the launcher already knows: the reviewed known-chains data
## (Workshop ids) plus any `parents` the service put on a mod row. Nothing is guessed: no parent known means
## nothing to warn about.

var _known: Dictionary = {}


## `document` is the parsed known-chains.json (format, version, chains[]).
func _init(document: Dictionary = {}) -> void:
	for entry: Dictionary in ManagerState.rows(document.get("chains")):
		var parents: Array[String] = []
		if entry.get("parents") is Array:
			var listed: Array = entry["parents"]
			for parent: Variant in listed:
				parents.append("workshop:" + str(parent))
		_known["workshop:" + str(entry.get("id", ""))] = parents


static func shipped() -> ChainParents:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/known-chains.json"))
	return ChainParents.new(ManagerState.object(parsed))


## Direct parents of `key`; `record` is the service row for the mod, when there is one.
func parents_of(key: String, record: Dictionary = {}) -> Array[String]:
	var found: Array[String] = []
	if _known.has(key):
		var listed: Array = _known[key]
		for parent: Variant in listed:
			found.append(str(parent))
	if record.get("parents") is Array:
		var rows: Array = record["parents"]
		for row: Variant in rows:
			var parent_key: String = str(ManagerState.object(row).get("key", "")) if row is Dictionary else str(row)
			if not parent_key.is_empty() and not found.has(parent_key):
				found.append(parent_key)
	return found


## Every mod `key` is a patch of, directly or through other patches (cycles are cut).
func ancestors_of(key: String, records: Dictionary = {}) -> Array[String]:
	var found: Array[String] = []
	var queue: Array[String] = [key]
	while not queue.is_empty():
		var current: String = queue.pop_front()
		for parent: String in parents_of(current, ManagerState.object(records.get(current))):
			if parent != key and not found.has(parent):
				found.append(parent)
				queue.append(parent)
	return found

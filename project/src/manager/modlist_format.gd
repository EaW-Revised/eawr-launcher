class_name ModlistFormat
extends RefCounted
## MO2 text interchange. Matching uses stable keys, Workshop ids and exact folder basenames only.


static func token(layer: Dictionary) -> String:
	var key: String = str(layer.get("key", ""))
	if key.begins_with("workshop:"):
		return key.trim_prefix("workshop:")
	var root: String = str(layer.get("root", "")).replace("\\", "/").trim_suffix("/")
	return root.get_file() if not root.is_empty() else key


static func encode(layers: Array[Dictionary], separators: Array[Dictionary]) -> String:
	var lines: PackedStringArray = PackedStringArray(["# Revised Launcher / MO2 modlist — highest priority first"])
	for index: int in layers.size() + 1:
		for separator: Dictionary in separators:
			if int(str(separator.get("before", -1))) == index:
				lines.append("-" + str(separator.get("label", "Group")).replace("\n", " ").replace("\r", " ") + "_separator")
		if index < layers.size():
			var layer: Dictionary = layers[index]
			var prefix: String = "*" if layer.get("unmanaged", false) == true else ("+" if layer.get("enabled", true) == true else "-")
			lines.append(prefix + token(layer))
	return "\n".join(lines) + "\n"


static func decode(text: String, records: Array[Dictionary]) -> Dictionary:
	var layers: Array[Dictionary] = []
	var separators: Array[Dictionary] = []
	var unknown: PackedStringArray = PackedStringArray()
	var seen: PackedStringArray = PackedStringArray()
	var keys: Dictionary = {}
	var folders: Dictionary = {}
	for record: Dictionary in records:
		keys[str(record.get("key", ""))] = record
		var name: String = token(record)
		var matches: Array[Dictionary] = ManagerState.rows(folders.get(name))
		matches.append(record)
		folders[name] = matches
	var number: int = 0
	for raw: String in text.trim_prefix("\ufeff").split("\n"):
		number += 1
		var line: String = raw.trim_suffix("\r")
		if line.is_empty() or line.begins_with("#"):
			continue
		var prefix: String = line.left(1)
		var name: String = line.substr(1)
		if not prefix in ["+", "-", "*"] or name.is_empty():
			unknown.append("Line %s: %s (invalid entry)" % [number, line])
			continue
		var matches: Array[Dictionary] = []
		if keys.has(name):
			matches.append(ManagerState.object(keys[name]))
		else:
			matches = ManagerState.rows(folders.get(name))
		if matches.is_empty() and name.ends_with("_separator"):
			separators.append({"id": ManagerListState.new_separator_id(), "before": layers.size(), "label": name.trim_suffix("_separator")})
			continue
		if matches.size() != 1:
			unknown.append("Line %s: %s (%s)" % [number, line, "ambiguous" if matches.size() > 1 else "unknown"])
			continue
		var key: String = str(matches[0].get("key", ""))
		if seen.has(key):
			unknown.append("Line %s: %s (duplicate)" % [number, line])
			continue
		seen.append(key)
		layers.append({"key": key, "root": str(matches[0].get("root", "")), "enabled": prefix == "+", "unmanaged": prefix == "*"})
	return {"layers": layers, "separators": separators, "unknown": unknown}


static func move(layers: Array[Dictionary], selected: PackedInt32Array, destination: int) -> Array[Dictionary]:
	var moved: Array[Dictionary] = []
	var rest: Array[Dictionary] = []
	var insertion: int = destination
	for index: int in layers.size():
		if selected.has(index):
			moved.append(layers[index])
			if index < destination:
				insertion -= 1
		else:
			rest.append(layers[index])
	insertion = clampi(insertion, 0, rest.size())
	for index: int in moved.size():
		rest.insert(insertion + index, moved[index])
	return rest

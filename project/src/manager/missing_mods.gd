class_name MissingMods
extends RefCounted
## Enabled layers of the selected profile that the launcher flags as missing (#73). Play refuses while any are listed,
## instead of starting the game without them. Disabled, unmanaged and not-installed collection members do not block.


static func labels(model: ManagerState) -> PackedStringArray:
	var states: Dictionary = {}
	for record: Dictionary in model.layer_rows + model.records:
		var key: String = str(record.get("key", ""))
		if record.has("state"):
			states[key] = str(record.get("state"))
	var found: PackedStringArray = PackedStringArray()
	for layer: Dictionary in ManagerState.rows(model.selected.get("layers")):
		if layer.get("enabled", true) != true or layer.get("unmanaged", false) == true or layer.get("collection_missing", false) == true:
			continue
		var key: String = str(layer.get("key", ""))
		if states.get(key, "") == "missing" and not found.has(model.label_for_key(key)):
			found.append(model.label_for_key(key))
	return found


## The refusal, or "" when every enabled mod is present.
static func note(model: ManagerState) -> String:
	var found: PackedStringArray = labels(model)
	if found.is_empty():
		return ""
	if found.size() == 1:
		return "%s is not installed, so this profile would play without it. Install it, or turn it off in the load order, before Play." % found[0]
	return "%d mods are not installed, so this profile would play without them: %s. Install them, or turn them off in the load order, before Play." \
		% [found.size(), ", ".join(found)]

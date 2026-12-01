class_name MissingMods
extends RefCounted
## Enabled layers of the selected profile that the launcher flags as missing (#73). Play refuses while any are listed,
## instead of starting the game without them. Disabled, unmanaged and not-installed collection members do not block.


## One label per missing layer key (#121 review): two different mods that share a display name are both named.
static func labels(model: ManagerState, profile: Variant = null) -> PackedStringArray:
	var states: Dictionary = {}
	for record: Dictionary in model.layer_rows + model.records:
		var key: String = str(record.get("key", ""))
		if record.has("state"):
			states[key] = str(record.get("state"))
	var found: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	var keys: PackedStringArray = PackedStringArray()
	var checked: Dictionary = model.selected if profile == null else ManagerState.object(profile)
	for layer: Dictionary in ManagerState.rows(checked.get("layers")):
		if layer.get("enabled", true) != true or layer.get("unmanaged", false) == true or layer.get("collection_missing", false) == true:
			continue
		var key: String = str(layer.get("key", ""))
		if states.get(key, "") == "missing" and not seen.has(key):
			seen[key] = true
			found.append(model.label_for_key(key))
			keys.append(key)
	# Two mods that share a name are told apart by where they are (#98: folder name or Workshop item, never the key).
	var shown: PackedStringArray = found.duplicate()
	for index: int in found.size():
		if found.count(found[index]) > 1 and not PlayerWords.where(keys[index]).is_empty():
			shown[index] += " (%s)" % PlayerWords.where(keys[index])
	return shown


## The refusal, or "" when every enabled mod is present.
static func note(model: ManagerState, profile: Variant = null) -> String:
	var found: PackedStringArray = labels(model, profile)
	if found.is_empty():
		return ""
	if found.size() == 1:
		return "%s is not installed, so this profile would play without it. Install it, or turn it off in the load order, before Play." % found[0]
	return "%d mods are not installed, so this profile would play without them: %s. Install them, or turn them off in the load order, before Play." \
		% [found.size(), ", ".join(found)]

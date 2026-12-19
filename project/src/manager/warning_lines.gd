class_name WarningLines
extends RefCounted
## The warnings under the found line (v7 places notices there). A code seen more than once collapses into one
## counted line, so a rig with many unnamed Workshop items shows one line, not one per item; at most MAX_LINES
## lines are shown. Details lists every warning in full. Presentation only.

const MAX_LINES: int = 3
## Counted wording for codes the player meets in numbers; any other repeated code gets the generic line
## "<count> <code> warnings, first: <first message>" (Details lists every one of them).
const SUMMARIES: Dictionary = {"EAWR-MODS-0001": "%d Workshop items have no name"}


## Every discovery and per-mod warning as {code, text, message}, in the service's order. text is the full Details
## line; message is the line without its code (prefixed with the mod's layer name for a per-mod warning).
static func entries(model: ManagerModel) -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	for warning: Dictionary in model.discovery_warnings:
		var code: String = str(warning.get("code", ""))
		var message: String = _player_message(code, warning, model)
		all.append({"code": code, "text": "%s: %s" % [code, str(warning.get("message", ""))], "message": message})
	var added: PackedStringArray = PackedStringArray() if model.names == null else ManualFolders.stored(model.names)
	for record: Dictionary in model.records:
		for warning: Dictionary in ManagerModel.rows(record.get("warnings")):
			var code: String = str(warning.get("code", ""))
			var key: String = str(record.get("key", ""))
			if code == "EAWR-MODS-0001" and ManualFolders.contains(added, ManualFolders.workshop_library(str(record.get("root", "")))):
				continue # copied Workshop mods: no Steam list comes with them
			var layer: String = model.layer_name(key)
			if code == "EAWR-MODS-0001" and not LayerNames.workshop_id(key).is_empty() and layer == "Workshop item " + LayerNames.workshop_id(key):
				layer = "Unnamed Workshop mod"
			var message: String = _player_message(code, warning, model)
			all.append({"code": code, "text": "%s - %s: %s" % [str(record.get("key", "")), code, str(warning.get("message", ""))], "message": "%s: %s" % [layer, message]})
	return all


static func _player_message(code: String, warning: Dictionary, model: ManagerModel) -> String:
	if code == "EAWR-MODS-0001":
		return "A Workshop mod has a folder but no name in Steam's Workshop list"
	return PlayerWords.scrub(str(warning.get("message", "")), model)


## The shown lines: one per code (counted when it repeats), first-seen order, capped with a "more" line.
static func lines(all: Array[Dictionary]) -> PackedStringArray:
	var codes: PackedStringArray = PackedStringArray()
	var firsts: PackedStringArray = PackedStringArray()
	var messages: PackedStringArray = PackedStringArray()
	var counts: PackedInt32Array = PackedInt32Array()
	for entry: Dictionary in all:
		var code: String = str(entry.get("code", ""))
		var at: int = codes.find(code)
		if at < 0:
			codes.append(code)
			firsts.append(str(entry.get("text", "")))
			messages.append(str(entry.get("message", entry.get("text", ""))))
			counts.append(1)
		else:
			counts[at] += 1
	var shown: PackedStringArray = PackedStringArray()
	for index: int in codes.size():
		if counts[index] == 1:
			shown.append(messages[index])
		elif SUMMARIES.has(codes[index]):
			shown.append(str(SUMMARIES[codes[index]]) % counts[index])
		else:
			shown.append("%d warnings, first: %s" % [counts[index], messages[index]])
	if shown.size() > MAX_LINES:
		var hidden: int = 0
		for index: int in range(MAX_LINES - 1, codes.size()):
			hidden += counts[index]
		shown.resize(MAX_LINES - 1)
		shown.append("%d more warnings: see Details" % hidden)
	return shown


## Every warning in full, one per line (the Details list).
static func details(all: Array[Dictionary]) -> String:
	var texts: PackedStringArray = PackedStringArray()
	for entry: Dictionary in all:
		texts.append(str(entry.get("message", "")))
	return "\n".join(texts)

class_name WarningLines
extends RefCounted
## The warnings under the found line (v7 places notices there). A code seen more than once collapses into one
## counted line, so a rig with many unnamed Workshop items shows one line, not one per item; at most MAX_LINES
## lines are shown. Details lists every warning in full. Presentation only.

const MAX_LINES: int = 3
## Counted wording for codes the player meets in numbers; any other repeated code gets the generic line.
const SUMMARIES: Dictionary = {"EAWR-MODS-0001": "%d Workshop items have no name"}


## Every discovery and per-mod warning as {code, text}, in the service's order.
static func entries(model: ManagerModel) -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	for warning: Dictionary in model.discovery_warnings:
		var code: String = str(warning.get("code", ""))
		all.append({"code": code, "text": "%s: %s" % [code, str(warning.get("message", ""))]})
	for record: Dictionary in model.records:
		for warning: Dictionary in ManagerModel.rows(record.get("warnings")):
			var code: String = str(warning.get("code", ""))
			all.append({"code": code, "text": "%s - %s: %s" % [model.layer_name(str(record.get("key", ""))), code,
				str(warning.get("message", ""))]})
	return all


## The shown lines: one per code (counted when it repeats), first-seen order, capped with a "more" line.
static func lines(all: Array[Dictionary]) -> PackedStringArray:
	var codes: PackedStringArray = PackedStringArray()
	var firsts: PackedStringArray = PackedStringArray()
	var counts: PackedInt32Array = PackedInt32Array()
	for entry: Dictionary in all:
		var code: String = str(entry.get("code", ""))
		var at: int = codes.find(code)
		if at < 0:
			codes.append(code)
			firsts.append(str(entry.get("text", "")))
			counts.append(1)
		else:
			counts[at] += 1
	var shown: PackedStringArray = PackedStringArray()
	for index: int in codes.size():
		if counts[index] == 1:
			shown.append(firsts[index])
		elif SUMMARIES.has(codes[index]):
			shown.append("%s (%s)" % [str(SUMMARIES[codes[index]]) % counts[index], codes[index]])
		else:
			shown.append("%d warnings like this (%s): %s" % [counts[index], codes[index], firsts[index]])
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
		texts.append(str(entry.get("text", "")))
	return "\n".join(texts)

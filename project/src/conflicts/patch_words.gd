class_name PatchWords
extends RefCounted
## What the file view says about a file that a submod changes with a patch (mods service 1.21): the "Why" column, and
## one line per changed value with whose value it replaced. The service decides who wins; this only words it.

## Lines shown under one file.
const MOST_LINES: int = 40
## A change that took over another patch's value.
const CLASH: Color = Color("ffd27f")
const QUIET: Color = Color("b8b8b8")


static func patches(entry: Dictionary) -> Array[Dictionary]:
	return ManagerState.rows(entry.get("patches"))


static func other_patches(entry: Dictionary) -> Array[Dictionary]:
	return ManagerState.rows(entry.get("other_patches"))


## Either copy is a patched file: the two are never "identical copies".
static func patched(entry: Dictionary) -> bool:
	return not patches(entry).is_empty() or not other_patches(entry).is_empty()


static func partial(entry: Dictionary) -> bool:
	return entry.get("partial", false) == true


## "queue" or "queue, tray".
static func names(features: Array[Dictionary]) -> String:
	var found: PackedStringArray = PackedStringArray()
	for feature: Dictionary in features:
		found.append(str(feature.get("feature", "")))
	return ", ".join(found)


## The "Why" of a row; "" when no patch is involved.
static func reason(section: String, entry: Dictionary, layer: String) -> String:
	if not patched(entry) or section == "dead":
		return ""
	var own: Array[Dictionary] = patches(entry)
	var others: Array[Dictionary] = other_patches(entry)
	if partial(entry):
		var winners: Array[Dictionary] = own if section == "wins" else others
		return "%s beats %s: both set the same, the stronger mod wins" % [names(_taking(winners, _weaker(section, entry, layer))),
			names(others if section == "wins" else own)]
	var beaten: Array[Dictionary] = _beaten(section, entry)
	if not beaten.is_empty():
		return overruled(beaten)
	var changing: Array[Dictionary] = others if section == "loses" else own
	var changes: int = 0
	for feature: Dictionary in changing:
		changes += int(str(feature.get("changes", 0)))
	return "patched by " + names(changing) + (": the file already has these values" if changes == 0 else "")


## The "Why" where a full copy makes patches useless.
static func overruled(beaten: Array[Dictionary]) -> String:
	return "a full copy of the file is stronger, so the %s %s no effect" % ["patch" if beaten.size() == 1 else "patches",
		names(beaten) + (" has" if beaten.size() == 1 else " have")]


## Whose values a change took over, each {layer, feature, before}: usually one, more when the change covers several places.
static func takes(edit: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var from: Dictionary = ManagerState.object(edit.get("replaces"))
	if not from.is_empty():
		result.append({"layer": str(from.get("layer", "")), "feature": str(from.get("feature", "")), "before": edit.get("before", "")})
		result.append_array(ManagerState.rows(edit.get("also_replaces")))
	return result


static func _takes_from(edit: Dictionary, layer: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for from: Dictionary in takes(edit):
		if str(from.get("layer", "")) == layer:
			result.append(from)
	return result


## The changes behind a row: {place, address, what, why, clash}.
static func lines(section: String, entry: Dictionary, layer: String, source: ConflictSource) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if section == "dead":
		return result
	var shown: Array[Dictionary] = _beaten(section, entry)
	var unused: bool = not shown.is_empty() # below a full copy that is used instead
	if not unused:
		shown = other_patches(entry) if section == "loses" else patches(entry)
	var only_from: String = _weaker(section, entry, layer) if partial(entry) else ""
	var left: int = 0
	for feature: Dictionary in shown:
		var edits: Array[Dictionary] = ManagerState.rows(feature.get("edits"))
		if only_from.is_empty():
			left += int(str(feature.get("changes", 0))) - edits.size()
		for edit: Dictionary in edits:
			var from: Array[Dictionary] = takes(edit) if only_from.is_empty() else _takes_from(edit, only_from)
			if not only_from.is_empty() and from.is_empty():
				continue
			if result.size() >= MOST_LINES:
				left += 1
				continue
			var seen: Dictionary = edit
			if not only_from.is_empty(): # the value of that mod, not of another one the change took over too
				seen = edit.duplicate()
				seen["before"] = from[0].get("before", "")
			result.append({"place": place(edit), "address": str(edit.get("place", "")), "what": what(seen), "clash": not from.is_empty() and not unused,
				"why": "not used" if unused else _why(str(feature.get("feature", "")), from, _winner(section, entry, layer), source)})
	if left > 0:
		result.append({"place": "%s more changes" % CountText.grouped(left), "address": "", "what": "", "why": "", "clash": false})
	return result


## The tag or attribute a change is at, with the name of the object around it; the whole address goes into the tooltip.
static func place(edit: Dictionary) -> String:
	var action: String = str(edit.get("action", ""))
	var where: String = str(edit.get("place", ""))
	if action != "append":
		where = short_address(where)
	match action:
		"add": return "added in " + where
		"remove": return "removed " + where
		"replace": return "replaced " + where
		"append": return "added code" if where.is_empty() else "function " + where
		"edit": return "text"
	return where


## "/Units/Ship[@Name='X']/Speed" -> "Speed (X)", "/GameConstants/Queue" -> "Queue".
static func short_address(address: String) -> String:
	var tag: String = ""
	var named: String = ""
	var quote: String = ""
	var inside: String = ""
	var in_test: bool = false
	for letter: String in address:
		if not quote.is_empty(): # a value may hold any sign
			if letter == quote:
				quote = ""
				named = inside
			else:
				inside += letter
		elif in_test and (letter == "'" or letter == "\""):
			quote = letter
			inside = ""
		elif letter == "[" or letter == "]":
			in_test = letter == "["
		elif letter == "/":
			tag = ""
		elif not in_test:
			tag += letter
	return tag if named.is_empty() else "%s (%s)" % [tag, named]


## "5 -> 15"; one side alone for something added or removed.
static func what(edit: Dictionary) -> String:
	var before: String = str(edit.get("before", ""))
	var after: String = str(edit.get("after", ""))
	match str(edit.get("action", "")):
		"append": return ""
		"add": return after
		"remove": return before
	return "%s → %s" % ["(none)" if before.is_empty() else before, "(empty)" if after.is_empty() else after]


static func _why(feature: String, from: Array[Dictionary], winner: String, source: ConflictSource) -> String:
	if from.is_empty():
		return feature
	var own: PackedStringArray = PackedStringArray()
	var others: PackedStringArray = PackedStringArray()
	for taken: Dictionary in from:
		var loser: String = str(taken.get("layer", ""))
		if loser == winner:
			own.append(str(taken.get("feature", "")))
		else:
			others.append("%s of %s" % [taken.get("feature", ""), source.layer_name(loser)])
	if others.is_empty():
		return "%s beats %s of the same mod: its file name comes later" % [feature, ", ".join(own)]
	if not own.is_empty():
		others.append("%s of the same mod" % ", ".join(own))
	return "%s beats %s: the stronger mod wins" % [feature, ", ".join(others)]


## The patches of the losing side, when all of them are lost: only a full copy does that.
static func _beaten(section: String, entry: Dictionary) -> Array[Dictionary]:
	if partial(entry) or section == "only":
		return []
	return other_patches(entry) if section == "wins" else patches(entry)


static func _weaker(section: String, entry: Dictionary, layer: String) -> String:
	return str(entry.get("other", "")) if section == "wins" else layer


static func _winner(section: String, entry: Dictionary, layer: String) -> String:
	return str(entry.get("other", "")) if section == "loses" else layer


## The features that took over a value of row `from`.
static func _taking(features: Array[Dictionary], from: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for feature: Dictionary in features:
		for edit: Dictionary in ManagerState.rows(feature.get("edits")):
			if not _takes_from(edit, from).is_empty():
				result.append(feature)
				break
	return result

class_name OrderGroups
extends RefCounted
## The load order as the list shows it: separator headings and mods in one sequence. A mod belongs to the nearest
## heading above it. Moves happen in this sequence and are turned back into the layer order and each separator's
## "before" index, so a move never changes which group any other mod is in.
## An entry is {"layer": index in the layer array} or {"separator": the separator itself}.


static func items(layer_count: int, separators: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for index: int in layer_count + 1:
		for separator: Dictionary in separators:
			if clampi(int(str(separator.get("before", 0))), 0, layer_count) == index:
				result.append({"separator": separator})
		if index < layer_count:
			result.append({"layer": index})
	return result


## {"layers": ..., "separators": ...} in the order of `entries`.
static func build(layers: Array[Dictionary], entries: Array[Dictionary]) -> Dictionary:
	var ordered: Array[Dictionary] = []
	var separators: Array[Dictionary] = []
	for entry: Dictionary in entries:
		if entry.has("layer"):
			ordered.append(layers[int(str(entry["layer"]))])
		else:
			var separator: Dictionary = ManagerState.object(entry["separator"]).duplicate()
			separator["before"] = ordered.size()
			separators.append(separator)
	return {"layers": ordered, "separators": separators}


## Position in `entries` of a row's metadata: a layer index, {"separator": id}, or anything else for the end.
static func find(entries: Array[Dictionary], row: Variant) -> int:
	for position: int in entries.size():
		var entry: Dictionary = entries[position]
		if row is int and entry.get("layer") == row:
			return position
		if row is Dictionary and entry.has("separator") and separator_id(entry) == str(ManagerState.object(row).get("separator", "")):
			return position
	return entries.size()


static func separator_id(entry: Dictionary) -> String:
	return str(ManagerState.object(entry.get("separator")).get("id", ""))


## Positions of the heading at `heading` and every mod under it.
static func group(entries: Array[Dictionary], heading: int) -> PackedInt32Array:
	var block: PackedInt32Array = PackedInt32Array([heading])
	for position: int in range(heading + 1, entries.size()):
		if entries[position].has("separator"):
			break
		block.append(position)
	return block


## Where the block may be put with the line the list draws, else -1. A group goes only between groups (anywhere
## else it would take another group's mods); `below` on a collapsed heading means below the whole group.
static func drop_position(entries: Array[Dictionary], block: PackedInt32Array, anchor: int, below: bool,
		collapsed: Dictionary) -> int:
	var position: int = mini(anchor + (1 if below else 0), entries.size())
	if block.is_empty() or entries[block[0]].has("layer"):
		return -1 if block.is_empty() else position
	if below and anchor < entries.size() and _is_collapsed(entries[anchor], collapsed):
		position = group(entries, anchor)[-1] + 1
	if position < entries.size() and not entries[position].has("separator"):
		return -1
	return -1 if position >= block[0] and position <= block[-1] + 1 else position


## The next place up (-1) or down (1) for the block, else -1. A group jumps a whole group; mods move one row and
## pass over collapsed groups, so a mod never vanishes under the player's keys.
static func step_position(entries: Array[Dictionary], block: PackedInt32Array, direction: int,
		collapsed: Dictionary) -> int:
	if block.is_empty():
		return -1
	if entries[block[0]].has("separator"):
		if direction > 0:
			var next: int = block[-1] + 1
			return group(entries, next)[-1] + 1 if next < entries.size() else -1
		for position: int in range(block[0] - 1, -1, -1):
			if entries[position].has("separator"):
				return position
		return -1
	var first: int = block[0] - 1 if direction < 0 else block[-1] + 2
	var last: int = -1 if direction < 0 else entries.size() + 1
	for position: int in range(first, last, direction):
		if position >= 0 and position <= entries.size() and not _lands_collapsed(entries, position, collapsed):
			return position
	return -1


## The id of the heading a mod put at `position` would sit under; "" above the first heading.
static func group_at(entries: Array[Dictionary], position: int) -> String:
	for index: int in range(mini(position, entries.size()) - 1, -1, -1):
		if entries[index].has("separator"):
			return separator_id(entries[index])
	return ""


static func _lands_collapsed(entries: Array[Dictionary], position: int, collapsed: Dictionary) -> bool:
	return collapsed.get(group_at(entries, position), false) == true


static func _is_collapsed(entry: Dictionary, collapsed: Dictionary) -> bool:
	return entry.has("separator") and collapsed.get(separator_id(entry), false) == true

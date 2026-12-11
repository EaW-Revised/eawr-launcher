class_name OrderGroups
extends RefCounted
## Separator headings and mods in one sequence. A mod belongs to the nearest heading above it. `items` gives the
## stored order (strongest first); the list shows `shown` (weakest first, the base game above it, each heading still
## over its own mods). Moves happen in the shown sequence and go back through `stored` into the layer order and each
## separator's "before" index, so a move never changes which group any other mod is in.
## An entry is {"layer": index in the layer array} or {"separator": the separator itself}.

## Label of the heading over the mods no separator holds. It is drawn, never stored.
const LOOSE_LABEL: String = "Not in a group"


static func items(layer_count: int, separators: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for index: int in layer_count + 1:
		for separator: Dictionary in separators:
			if clampi(int(str(separator.get("before", 0))), 0, layer_count) == index:
				result.append({"separator": separator})
		if index < layer_count:
			result.append({"layer": index})
	return result


## The stored sequence turned for the screen. With separators, the ungrouped mods come last under the drawn heading.
static func shown(entries: Array[Dictionary]) -> Array[Dictionary]:
	var blocks: Array[Array] = _blocks(entries)
	var loose: Array = blocks.pop_front()
	var result: Array[Dictionary] = []
	var headed: bool = not blocks.is_empty()
	blocks.reverse()
	for block: Array in blocks:
		var heading: Dictionary = block[0]
		_append_reversed(result, heading, block.slice(1))
	_append_reversed(result, {"separator": {"id": "", "loose": true, "label": LOOSE_LABEL}} if headed else {}, loose)
	return result


## The inverse of `shown`. Mods left above the first heading (its separator was removed) join that heading.
static func stored(entries: Array[Dictionary]) -> Array[Dictionary]:
	var blocks: Array[Array] = _blocks(entries)
	var unheaded: Array = blocks.pop_front()
	var result: Array[Dictionary] = []
	if blocks.is_empty():
		_append_reversed(result, {}, unheaded)
		return result
	blocks[0] = [blocks[0][0]] + unheaded + blocks[0].slice(1)
	var loose: Array = blocks.pop_back()
	_append_reversed(result, {}, loose.slice(1))
	blocks.reverse()
	for block: Array in blocks:
		var heading: Dictionary = block[0]
		_append_reversed(result, heading, block.slice(1))
	return result


static func is_loose(entry: Dictionary) -> bool:
	return ManagerState.object(entry.get("separator")).get("loose", false) == true


## [mods before the first heading, [heading, mods...], ...]
static func _blocks(entries: Array[Dictionary]) -> Array[Array]:
	var blocks: Array[Array] = [[]]
	for entry: Dictionary in entries:
		if entry.has("separator"):
			blocks.append([entry])
		else:
			blocks[-1].append(entry)
	return blocks


static func _append_reversed(result: Array[Dictionary], heading: Dictionary, mods: Array) -> void:
	if not heading.is_empty():
		result.append(heading)
	for index: int in range(mods.size() - 1, -1, -1):
		result.append(mods[index])


## {"layers": ..., "separators": ...} in the order of the stored sequence `entries`.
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
	if block.is_empty():
		return -1
	if entries[block[0]].has("layer"):
		# With separators every mod sits under a heading, so nothing goes above the first one.
		return -1 if position == 0 and not entries.is_empty() and entries[0].has("separator") else position
	if below and anchor < entries.size() and _is_collapsed(entries[anchor], collapsed):
		position = group(entries, anchor)[-1] + 1
	if position < entries.size() and not entries[position].has("separator"):
		return -1
	# The ungrouped mods stay last.
	if position == entries.size() and entries.any(is_loose):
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
			return group(entries, next)[-1] + 1 if next < entries.size() and not is_loose(entries[next]) else -1
		for position: int in range(block[0] - 1, -1, -1):
			if entries[position].has("separator"):
				return position
		return -1
	var first: int = block[0] - 1 if direction < 0 else block[-1] + 2
	var last: int = -1 if direction < 0 else entries.size() + 1
	var floor_position: int = 1 if entries[0].has("separator") else 0
	for position: int in range(first, last, direction):
		if position >= floor_position and position <= entries.size() and not _lands_collapsed(entries, position, collapsed):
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

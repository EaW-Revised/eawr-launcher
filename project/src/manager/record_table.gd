class_name RecordTable
extends RefCounted
## Turns one records.get answer into display rows. Presentation only: every value, the
## classification ("how") and the winner flag come from the service; nothing is resolved here.

const HOW_MARK: Dictionary = {
	"own": "[=] OWN", "overridden": "[~] OVERRIDDEN", "inherited": "[^] INHERITED",
	"merged": "[&] MERGED", "added": "[+] ADDED", "dropped": "[-] DROPPED",
}
const EMPTY_TEXT: String = "(empty)"
const DROPPED_TEXT: String = "(dropped)"
const TOO_LARGE_TEXT: String = "(too large to show)"
const SEPARATOR: String = "\u001f"

## Column titles: Tag, Vanilla (effective), one per layer (or layer/type), Effective, How.
var titles: PackedStringArray = PackedStringArray()
var authored_keys: Array[String] = []
## Each row: {"cells": PackedStringArray, "how": String, "children": Array[Dictionary]}.
var rows: Array[Dictionary] = []


## layer_order: layer keys, lowest priority (base) first; unknown layers follow.
## expanded: split every layer column into one sub-column per type of the variant chain.
static func build(detail: Dictionary, layer_order: Array[String], expanded: bool) -> RecordTable:
	var table: RecordTable = RecordTable.new()
	var tags: Array[Dictionary] = ManagerState.rows(detail.get("tags"))
	var record_id: String = str(detail.get("id", ""))
	var chain: Array[String] = []
	var chain_value: Variant = detail.get("variant_chain")
	if chain_value is Array:
		var chain_array: Array = chain_value
		for entry: Variant in chain_array:
			chain.append(str(entry))
	var present: Dictionary = {}
	for tag: Dictionary in tags:
		for authored: Dictionary in ManagerState.rows(tag.get("authored")):
			if expanded or str(authored.get("object_id", "")) == record_id:
				present[_column_key(authored)] = true
	table.authored_keys = _order_columns(present, layer_order, chain)
	table.titles = PackedStringArray(["Tag", "Vanilla (effective)"])
	for key: String in table.authored_keys:
		table.titles.append(_column_title(key, expanded))
	table.titles.append("Effective")
	table.titles.append("How")
	for tag: Dictionary in tags:
		table.rows.append(table._tag_row(tag, record_id))
	return table


func width() -> int:
	return titles.size()


func how_column() -> int:
	return titles.size() - 1


static func how_text(how: String) -> String:
	return str(HOW_MARK.get(how, how.to_upper()))


static func node_text(node: Dictionary) -> String:
	var raw: String = str(node.get("raw_text", ""))
	var text: String = raw
	if raw.is_empty():
		var count: int = ManagerState.rows(node.get("children")).size()
		text = EMPTY_TEXT if count == 0 else "(%d sub-tags)" % count
	for attribute: Dictionary in ManagerState.rows(node.get("attributes")):
		text += " [%s=%s]" % [str(attribute.get("name", "")), str(attribute.get("value", ""))]
	return text


static func _column_key(authored: Dictionary) -> String:
	var source: Dictionary = ManagerState.object(authored.get("source"))
	return str(source.get("layer_id", "")) + SEPARATOR + str(authored.get("object_id", ""))


static func _column_title(key: String, expanded: bool) -> String:
	var parts: PackedStringArray = key.split(SEPARATOR)
	return "%s / %s" % [parts[0], parts[1]] if expanded else parts[0]


static func _order_columns(present: Dictionary, layer_order: Array[String], chain: Array[String]) -> Array[String]:
	var keys: Array[String] = []
	for key: Variant in present.keys():
		keys.append(str(key))
	keys.sort_custom(func(a: String, b: String) -> bool:
		var pa: PackedStringArray = a.split(SEPARATOR)
		var pb: PackedStringArray = b.split(SEPARATOR)
		var la: int = layer_order.find(pa[0]) if layer_order.has(pa[0]) else 1000
		var lb: int = layer_order.find(pb[0]) if layer_order.has(pb[0]) else 1000
		if la != lb:
			return la < lb
		if pa[0] != pb[0]:
			return pa[0] < pb[0]
		var ta: int = chain.find(pa[1]) if chain.has(pa[1]) else 1000
		var tb: int = chain.find(pb[1]) if chain.has(pb[1]) else 1000
		return ta < tb if ta != tb else pa[1] < pb[1])
	return keys


func _blank() -> PackedStringArray:
	var cells: PackedStringArray = PackedStringArray()
	cells.resize(width())
	return cells


func _tag_row(tag: Dictionary, record_id: String) -> Dictionary:
	var cells: PackedStringArray = _blank()
	var how: String = str(tag.get("how", ""))
	var effective_column: int = authored_keys.size() + 2
	var sub: Array[Dictionary] = []
	cells[0] = str(tag.get("tag", ""))
	cells[1] = _effective_text(tag.get("vanilla"), record_id)
	sub.append({"col": 1, "nodes": _children_of(_effective_nodes(tag.get("vanilla")))})
	for index: int in authored_keys.size():
		var occurrences: Array[Dictionary] = []
		for authored: Dictionary in ManagerState.rows(tag.get("authored")):
			if _column_key(authored) == authored_keys[index]:
				occurrences.append(authored)
		if occurrences.is_empty():
			continue
		occurrences.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(str(a.get("definition_order", 0))) < int(str(b.get("definition_order", 0))))
		cells[index + 2] = _authored_text(occurrences)
		var nodes: Array[Dictionary] = []
		for occurrence: Dictionary in occurrences:
			nodes.append_array(ManagerState.rows(occurrence.get("values")))
		sub.append({"col": index + 2, "nodes": _children_of(nodes)})
	var effective: Variant = tag.get("effective")
	cells[effective_column] = _effective_text(effective, record_id)
	if how == "dropped" and cells[effective_column].is_empty():
		cells[effective_column] = DROPPED_TEXT
	sub.append({"col": effective_column, "nodes": _children_of(_effective_nodes(effective))})
	cells[effective_column + 1] = how_text(how)
	if tag.get("too_large") == true:
		# Protocol 1.11: the service sends only the name and how for a tag too large for one answer.
		cells[effective_column] = TOO_LARGE_TEXT
	return {"cells": cells, "how": how, "children": _merge(sub)}


## The tag's own value nodes are the row itself; their sub-tags become the nested rows.
static func _children_of(nodes: Array[Dictionary]) -> Array[Dictionary]:
	var children: Array[Dictionary] = []
	for node: Dictionary in nodes:
		children.append_array(ManagerState.rows(node.get("children")))
	return children


static func _authored_text(occurrences: Array[Dictionary]) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for index: int in occurrences.size():
		var occurrence: Dictionary = occurrences[index]
		var text: String = _nodes_text(occurrence.get("values"))
		if occurrence.get("winner", false) == true:
			text = "> " + text
		if occurrences.size() > 1:
			text = "#%d %s" % [index + 1, text]
		parts.append(text)
	return " | ".join(parts)


static func _nodes_text(value: Variant) -> String:
	var values: PackedStringArray = PackedStringArray()
	for node: Dictionary in ManagerState.rows(value):
		values.append(node_text(node))
	return "; ".join(values)


static func _effective_nodes(value: Variant) -> Array[Dictionary]:
	var nodes: Array[Dictionary] = []
	for entry: Dictionary in ManagerState.rows(value):
		nodes.append(ManagerState.object(entry.get("node")))
	return nodes


static func _effective_text(value: Variant, record_id: String) -> String:
	var values: PackedStringArray = PackedStringArray()
	for entry: Dictionary in ManagerState.rows(value):
		var text: String = node_text(ManagerState.object(entry.get("node")))
		var origin: String = str(entry.get("source_object_id", ""))
		if not origin.is_empty() and origin != record_id:
			text += " (from %s)" % origin
		values.append(text)
	return "; ".join(values)


## Sub-tags of the same name and position line up in one row across all columns.
func _merge(entries: Array[Dictionary]) -> Array[Dictionary]:
	var order: Array[String] = []
	var slots: Dictionary = {}
	for entry: Dictionary in entries:
		var counters: Dictionary = {}
		var column: int = int(str(entry.get("col", 0)))
		for node: Dictionary in ManagerState.rows(entry.get("nodes")):
			var name: String = str(node.get("name", ""))
			var ordinal: int = int(str(counters.get(name, 0)))
			counters[name] = ordinal + 1
			var key: String = "%s#%d" % [name, ordinal]
			if not slots.has(key):
				var fresh: PackedStringArray = _blank()
				fresh[0] = name
				slots[key] = {"cells": fresh, "sub": [] as Array[Dictionary]}
				order.append(key)
			var slot: Dictionary = slots[key]
			var cells: PackedStringArray = slot["cells"]
			cells[column] = node_text(node)
			slot["cells"] = cells
			var slot_sub: Array[Dictionary] = slot["sub"]
			slot_sub.append({"col": column, "nodes": ManagerState.rows(node.get("children"))})
	var result: Array[Dictionary] = []
	for key: String in order:
		var slot: Dictionary = slots[key]
		var sub: Array[Dictionary] = slot["sub"]
		result.append({"cells": slot["cells"], "how": "", "children": _merge(sub)})
	return result

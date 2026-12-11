class_name OrderMoves
extends RefCounted
## Drag, button, keyboard and controller moves of mods and separator groups in the editor's draft.

var editor: LoadOrderEditor


func _init(owner_editor: LoadOrderEditor) -> void:
	editor = owner_editor


## Puts the dragged mods or group where the list drew the line.
func drop(moved: Dictionary, anchor: Variant, below: bool) -> void:
	var entries: Array[Dictionary] = _entries()
	var block: PackedInt32Array = _block(entries, moved)
	var position: int = _drop_position(entries, block, anchor, below)
	if position >= 0:
		_move(entries, block, position)


func can_drop(moved: Dictionary, anchor: Variant, below: bool) -> bool:
	var entries: Array[Dictionary] = _entries()
	return _drop_position(entries, _block(entries, moved), anchor, below) >= 0


## One place up (-1) or down (1) for the selected mods or the selected group.
func step(direction: int) -> void:
	var entries: Array[Dictionary] = _entries()
	var block: PackedInt32Array = _selected_block(entries)
	var position: int = OrderGroups.step_position(entries, block, direction, editor.extras.collapsed)
	if position >= 0:
		_move(entries, block, position)


## Removes a separator. Its mods stay where they are and join the group above them on screen (the one below for
## the first separator). That group opens, so they do not vanish into it.
func remove_heading(id: String) -> void:
	var before: Array[Dictionary] = _entries()
	var at: int = OrderGroups.find(before, {"separator": id})
	var takes: String = OrderGroups.group_at(before, at)
	if takes.is_empty() and at < before.size():
		var next: int = OrderGroups.group(before, at)[-1] + 1
		takes = OrderGroups.separator_id(before[next]) if next < before.size() else ""
	if not takes.is_empty():
		editor.extras.collapsed[takes] = false
	var entries: Array[Dictionary] = before.filter(func(entry: Dictionary) -> bool:
		return not entry.has("separator") or OrderGroups.is_loose(entry) or OrderGroups.separator_id(entry) != id)
	if not entries.any(func(entry: Dictionary) -> bool: return entry.has("separator") and not OrderGroups.is_loose(entry)):
		entries.assign(entries.filter(func(entry: Dictionary) -> bool: return entry.has("layer")))
	var built: Dictionary = OrderGroups.build(ManagerState.rows(editor.draft.get("layers")), OrderGroups.stored(entries))
	editor.draft["separators"] = built["separators"]


func _drop_position(entries: Array[Dictionary], block: PackedInt32Array, anchor: Variant, below: bool) -> int:
	# A fixed base row takes a drop only on its lower edge (LoadOrderTree): that is the top of the mods.
	var fixed: bool = not (anchor is int or anchor is Dictionary)
	return OrderGroups.drop_position(entries, block, 0 if fixed else OrderGroups.find(entries, anchor),
		below and not fixed, editor.extras.collapsed)


func _entries() -> Array[Dictionary]:
	return OrderGroups.shown(OrderGroups.items(ManagerState.rows(editor.draft.get("layers")).size(),
		ManagerState.rows(editor.draft.get("separators"))))


## A dragged mod takes the rest of the selection with it when it is part of that selection.
func _block(entries: Array[Dictionary], moved: Dictionary) -> PackedInt32Array:
	if moved.has("separator"):
		var heading: int = OrderGroups.find(entries, moved)
		return OrderGroups.group(entries, heading) if heading < entries.size() else PackedInt32Array()
	var source: int = int(str(moved.get("source", -1)))
	var indices: PackedInt32Array = editor.selected_indices()
	if not indices.has(source):
		indices = PackedInt32Array([source])
	var block: PackedInt32Array = PackedInt32Array()
	for index: int in indices:
		var position: int = OrderGroups.find(entries, index)
		if position < entries.size():
			block.append(position)
	block.sort()
	return block


func _selected_block(entries: Array[Dictionary]) -> PackedInt32Array:
	if not editor._selected_separator.is_empty():
		return _block(entries, {"separator": editor._selected_separator})
	return PackedInt32Array() if editor._selected < 0 else _block(entries, {"source": editor._selected})


func _move(entries: Array[Dictionary], block: PackedInt32Array, position: int) -> void:
	var moved: Array[Dictionary] = ModlistFormat.move(entries, block, position)
	if editor.is_locked() or moved == entries:
		return
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers"))
	var built: Dictionary = OrderGroups.build(layers, OrderGroups.stored(moved))
	editor._selected = -1
	editor._selected_separator = ""
	editor._selected_keys.clear()
	var first: Dictionary = entries[block[0]]
	if first.has("separator"):
		editor._selected_separator = OrderGroups.separator_id(first)
	else:
		for at: int in block:
			editor._selected_keys.append(str(layers[int(str(entries[at]["layer"]))].get("key", "")))
		editor._selected = ManagerState.rows(built["layers"]).find(layers[int(str(first["layer"]))])
		# Mods put into a collapsed group open it, so they stay in view.
		var group: String = OrderGroups.group_at(moved, moved.find(first))
		if editor.extras.collapsed.get(group, false) == true:
			editor.extras.collapsed[group] = false
			editor.draft["collapsed"] = editor.extras.collapsed.duplicate()
	editor.draft["layers"] = built["layers"]
	editor.draft["separators"] = built["separators"]
	editor._edit()

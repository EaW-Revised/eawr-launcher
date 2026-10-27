class_name OrderListRows
extends RefCounted
## Native row presentation; service records are indexed once for each render.

var by_key: Dictionary = {}


func render(editor: LoadOrderEditor) -> void:
	by_key.clear()
	for record: Dictionary in editor.model.records + editor.model.layer_rows:
		var key: String = str(record.get("key", ""))
		var info: Dictionary = ManagerState.object(by_key.get(key))
		info.merge(record, true)
		by_key[key] = info
	editor._tree.clear()
	var root: TreeItem = editor._tree.create_item()
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers"))
	var separators: Array[Dictionary] = ManagerState.rows(editor.draft.get("separators"))
	var groups: Dictionary = {}
	for separator: Dictionary in separators:
		var before: int = int(str(separator.get("before", 0)))
		var at_position: Array[Dictionary] = ManagerState.rows(groups.get(before))
		at_position.append(separator)
		groups[before] = at_position
	var present: Dictionary = {}
	for index: int in layers.size() + 1:
		for separator: Dictionary in ManagerState.rows(groups.get(index)):
			var id: String = str(separator["id"])
			var heading: TreeItem = editor._row(root, "", "", "")
			var collapsed: bool = editor.extras.collapsed.get(id, false) == true
			heading.set_text(0, ("> " if collapsed else "v ") + str(separator.get("label", "")))
			heading.set_tooltip_text(0, "Enter or double-click to collapse / expand this group.")
			heading.set_text(3, "")
			heading.set_metadata(0, {"separator": id})
			heading.set_expand_right(0, true)
			if id == editor._selected_separator:
				heading.select(0)
		if index == layers.size():
			break
		var key: String = str(layers[index].get("key", ""))
		present[key] = true
		var info: Dictionary = ManagerState.object(by_key.get(key))
		var row: TreeItem = editor._row(root, "", "", "")
		row.set_text(0, str(layers.size() - index))
		row.set_cell_mode(1, TreeItem.CELL_MODE_CHECK)
		var unmanaged: bool = layers[index].get("unmanaged", false) == true
		var editable: bool = not editor._tree.locked and not unmanaged
		var enabled: bool = layers[index].get("enabled", true) == true and not unmanaged
		row.set_editable(1, editable)
		row.set_checked(1, enabled)
		row.set_text(2, editor.model.names.display(key, str(info.get("name", ""))))
		row.set_text(3, "unmanaged, not loaded" if unmanaged else str(info.get("state", "unknown")))
		if layers[index].get("collection_missing", false) == true:
			row.set_text(3, "Collection member: not installed / unknown")
		if editor.model.workshop_updates.get(key, false) == true:
			row.set_text(3, row.get_text(3) + " • Update available")
		row.set_text(4, str(info.get("version", "")))
		row.set_text(5, str(info.get("updated", info.get("time_updated", ""))))
		row.set_metadata(0, index)
		if editor._selected_keys.has(key) or (editor._selected_keys.is_empty() and index == editor._selected):
			row.select(0)
	editor._row(root, "Forces of Corruption", "always last (fixed)", "base game")
	editor._row(root, "Empire at War", "always last (fixed)", "base game")
	editor._add.clear()
	editor._available.clear()
	for record: Dictionary in editor.model.records:
		var key: String = str(record.get("key", ""))
		if not present.has(key):
			editor._available.append(record)
			editor._add.add_item(editor.model.names.display(key, str(ManagerState.object(by_key.get(key)).get("name", ""))))

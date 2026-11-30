class_name OrderListRows
extends RefCounted
## Native row presentation; service records are indexed once for each render.

## Source text of the two base-game rows (as the mock-up's Source column); the fixed position is a tooltip.
const BASE_GAME: String = "Base game"
const ALWAYS_LAST: String = "Always last (fixed): the base game loads after every mod."
## Service row states a player must act on. Anything else (update available, downloading, still discovering) is no warning.
const ACTION_STATES: PackedStringArray = ["missing", "broken", "invalid", "error"]

var by_key: Dictionary = {}
var missing: PackedStringArray = PackedStringArray()


func render(editor: LoadOrderEditor) -> void:
	by_key.clear()
	missing.clear()
	for record: Dictionary in editor.model.layer_rows + editor.model.records:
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
		_icon(editor, row, key, info)
		var state: String = str(info.get("state", "missing" if editor.model.discovery_complete else "unknown"))
		var status: String = "unmanaged, not loaded" if unmanaged else _state_text(state)
		row.set_text(3, _source(key, info))
		if state == "missing" and not unmanaged and layers[index].get("collection_missing", false) != true:
			missing.append(row.get_text(2))
			status += ": no longer installed; stays in your order until removed"
		if layers[index].get("collection_missing", false) == true:
			status = "Collection member: not installed / unknown"
		if editor.model.workshop_updates.get(key, false) == true:
			status += " • Update available"
		if enabled and not editor.dirty:
			_file_flags(row, editor.model.file_conflicts, key)
		row.set_metadata(3, status)
		var gone: bool = layers[index].get("collection_missing", false) == true
		if not unmanaged and needs_action(state, gone, editor.model.discovery_complete):
			if not row.get_text(2).ends_with(" ⚠"):
				row.set_text(2, row.get_text(2) + " ⚠")
			row.set_custom_color(2, Color("e8b85a"))
		row.set_metadata(0, index)
		if editor._selected_keys.has(key) or (editor._selected_keys.is_empty() and index == editor._selected):
			row.select(0)
	for info: Dictionary in editor.model.layer_rows:
		if info.get("key") == "builtin:revised" and info.get("kind") == "builtin" and editor.model.client.has_capability("settings.set_builtin_layer") and ModsServiceClient._protocol_of(editor.model.client.hello_result).y >= 8:
			var builtin: TreeItem = editor._row(root, str(info.get("name", "Revised")), "built-in", "")
			builtin.set_metadata(0, "builtin:revised")
			builtin.set_cell_mode(1, TreeItem.CELL_MODE_CHECK)
			var builtin_enabled: bool = editor._builtin_pending if editor._builtin_request >= 0 else info.get("enabled") == true
			builtin.set_checked(1, builtin_enabled)
			builtin.set_editable(1, not editor._tree.locked and editor.model.game_profile.is_empty() and editor._builtin_request < 0)
			builtin.set_tooltip_text(1, "Applies on the next game start")
			builtin.set_tooltip_text(2, "Version: " + AboutText.version_cell(info.get("version")))
			if info.get("state") == "missing":
				builtin.set_text(2, builtin.get_text(2) + " ⚠")
				builtin.set_custom_color(2, Color("e8b85a"))
				builtin.set_tooltip_text(2, builtin.get_tooltip_text(2) + "\n" + str(info.get("note", "")))
			break
	var expansion: TreeItem = editor._row(root, "Forces of Corruption", "", BASE_GAME)
	var base: TreeItem = editor._row(root, "Empire at War", "", BASE_GAME)
	expansion.set_tooltip_text(2, ALWAYS_LAST)
	base.set_tooltip_text(2, ALWAYS_LAST)
	if not editor.dirty:
		_file_flags(expansion, editor.model.file_conflicts, "expansion")
		_file_flags(base, editor.model.file_conflicts, "base")
	var available: Array[Dictionary] = []
	var labels: PackedStringArray = PackedStringArray()
	for record: Dictionary in editor.model.records:
		var key: String = str(record.get("key", ""))
		if not present.has(key) and str(record.get("kind", "")) != "builtin" and key != "builtin:revised":
			available.append(record)
			labels.append(editor.model.names.display(key, str(ManagerState.object(by_key.get(key)).get("name", ""))))
	var old_labels: PackedStringArray = PackedStringArray()
	for index: int in editor._add.item_count:
		old_labels.append(editor._add.get_item_text(index))
	var old_key: String = ""
	if editor._add.selected >= 0 and editor._add.selected < editor._available.size():
		old_key = str(editor._available[editor._add.selected].get("key", ""))
	var old_keys: Array[String] = []
	var new_keys: Array[String] = []
	for record: Dictionary in editor._available:
		old_keys.append(str(record.get("key", "")))
	for record: Dictionary in available:
		new_keys.append(str(record.get("key", "")))
	editor._available = available
	if old_keys != new_keys or old_labels != labels:
		editor._add.clear()
		for label: String in labels:
			editor._add.add_item(label)
		var selected: int = new_keys.find(old_key)
		if selected >= 0:
			editor._add.select(selected)


## Icon before the name: the mod's own picture when it has one, else the initials tile.
## Asking is free after the first time; nothing here reads a file.
func _icon(editor: LoadOrderEditor, row: TreeItem, key: String, info: Dictionary) -> void:
	editor.extras.icons.request(key, str(info.get("root", "")), icon_name(info))
	row.set_icon_max_width(2, ModIconStore.SMALL)
	row.set_icon(2, editor.extras.icons.small_texture(key, row.get_text(2)))
	row.set_metadata(2, key)


func apply_icons(editor: LoadOrderEditor) -> void:
	var row: TreeItem = editor._tree.get_root().get_first_child() if editor._tree.get_root() != null else null
	while row != null:
		var key: Variant = row.get_metadata(2)
		if key is String:
			row.set_icon(2, editor.extras.icons.small_texture(str(key), row.get_text(2)))
		row = row.get_next()


static func icon_name(info: Dictionary) -> String:
	return ModinfoView.icon(info)


static func _file_flags(row: TreeItem, files: FileConflictsModel, key: String) -> void:
	if files == null:
		return
	var totals: Dictionary = files.layer_totals(key)
	if totals.is_empty():
		return
	if int(str(totals.get("wins", 0))) > 0 or int(str(totals.get("loses", 0))) > 0:
		row.set_text(2, row.get_text(2) + " ⚠")
		row.set_custom_color(2, Color("e8b85a"))
	row.set_tooltip_text(3, FileConflictsModel.flags(totals) + "\n" + FileConflictsModel.counts_text(totals))


## True only for what a player must act on: a missing, broken or invalid mod. Never while discovery runs.
static func needs_action(state: String, collection_missing: bool, discovery_complete: bool) -> bool:
	return discovery_complete and (collection_missing or ACTION_STATES.has(state))


static func _state_text(state: String) -> String:
	if state == "downloading":
		return "Steam is downloading"
	if state == "needs-update":
		return "Steam lists an update"
	return state


func missing_notice() -> String:
	return "" if missing.is_empty() else "%s is no longer installed. The missing layer stays in your order until you remove it." % ", ".join(missing)


static func _source(key: String, info: Dictionary) -> String:
	if key.begins_with("workshop:"):
		return "Workshop"
	var kind: String = str(info.get("kind", ""))
	if kind.is_empty():
		return "Local"
	# Sentence case as in mock-up v7: "mods-folder" reads "Mods folder", not "Mods Folder".
	var words: String = kind.replace("-", " ").replace("_", " ")
	return words.left(1).to_upper() + words.substr(1)

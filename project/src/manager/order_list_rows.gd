class_name OrderListRows
extends RefCounted
## Native row presentation; service records are indexed once for each render.

## Source text of the two base-game rows (as the mock-up's Source column); the fixed position is a tooltip.
const BASE_GAME: String = "Base game"
## The list's two headings, worded as in the mock-up (the lock and the order are the same as the tooltips say).
const BASE_HEADING: String = "Base game (fixed)"
const MODS_HEADING: String = "Mods: your load order. The further down a mod is, the stronger it is."
const ALWAYS_FIRST: String = "Always first (fixed): every mod below overrides the base game."
## Service row states a player must act on. Anything else (update available, downloading, still discovering) is no warning.
const ACTION_STATES: PackedStringArray = ["missing", "broken", "invalid", "error"]
## Background of the base game, mods and official patch headings.
const SECTION_BAND: Color = Color(0.0, 0.0, 0.0, 0.45)
## Icon keys of the rows that are not mods: the two base games (their exe's own icon) and the built-in Revised layer
## (a placeholder tile until it has art of its own).
const EAW: String = "base:eaw"
const FOC: String = "base:foc"
const REVISED: String = "builtin:revised"
## A Workshop item Steam will not name (private, friends-only or unlisted: the public lookup answers result 9) and
## that has no modinfo name keeps "Workshop item <id>"; the row says why and how to give it a name. No local file
## holds a real title: appworkshop_32470.acf lists only ids, sizes and times, and picture file names are no titles.
const UNNAMED_MARK: String = "  (no name from Steam)"
const UNNAMED_HINT: String = "Steam does not share this item's name (private or unlisted). Right-click > Rename display name."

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
	var fixed: Array[TreeItem] = []
	if AdvancedMode.on(editor.model):
		_section(editor, root, BASE_HEADING)
		fixed = [editor._row(root, "Empire at War", "", BASE_GAME), editor._row(root, "Forces of Corruption", "", BASE_GAME)]
		for row: TreeItem in fixed:
			row.set_tooltip_text(LoadOrderTree.COL_NAME, ALWAYS_FIRST)
		_revised_row(editor, root)
	_section(editor, root, MODS_HEADING)
	var present: Dictionary = {}
	for entry: Dictionary in OrderGroups.shown(OrderGroups.items(layers.size(), ManagerState.rows(editor.draft.get("separators")))):
		if entry.has("separator"):
			_heading(editor, root, ManagerState.object(entry["separator"]))
			continue
		var index: int = int(str(entry["layer"]))
		var key: String = str(layers[index].get("key", ""))
		present[key] = true
		var info: Dictionary = ManagerState.object(by_key.get(key))
		var row: TreeItem = editor._row(root, "", "", "")
		row.set_text(0, str(layers.size() - index))
		row.set_cell_mode(1, TreeItem.CELL_MODE_CHECK)
		var unmanaged: bool = layers[index].get("unmanaged", false) == true
		var editable: bool = not editor.is_locked() and not unmanaged
		var enabled: bool = layers[index].get("enabled", true) == true and not unmanaged
		row.set_editable(1, editable)
		row.set_checked(1, enabled)
		row.set_text(LoadOrderTree.COL_NAME, editor.model.names.display(key, str(info.get("name", ""))))
		_icon(editor, row, key, info)
		var hint: String = unnamed_hint(key, row.get_text(LoadOrderTree.COL_NAME))
		if not hint.is_empty():
			row.set_text(LoadOrderTree.COL_NAME, row.get_text(LoadOrderTree.COL_NAME) + UNNAMED_MARK)
			row.set_tooltip_text(LoadOrderTree.COL_NAME, hint)
		var state: String = str(info.get("state", "missing" if editor.model.discovery_complete else "unknown"))
		var status: String = "unmanaged, not loaded" if unmanaged else _state_text(state)
		row.set_text(LoadOrderTree.COL_SOURCE, _source(key, info))
		if state == "missing" and not unmanaged and layers[index].get("collection_missing", false) != true:
			missing.append(row.get_text(LoadOrderTree.COL_NAME))
			status += ": no longer installed; stays in your order until removed"
		if layers[index].get("collection_missing", false) == true:
			status = "Collection member: not installed / unknown"
		if editor.model.workshop_updates.get(key, false) == true:
			status += " • Update available"
		if enabled and not editor.dirty and (editor.model.conflicts == null or not editor.model.conflicts.available()):
			_file_flags(row, editor.model.file_conflicts, key)
		if not hint.is_empty():
			status += " • " + hint
		row.set_metadata(LoadOrderTree.COL_SOURCE, status)
		var gone: bool = layers[index].get("collection_missing", false) == true
		if not unmanaged and needs_action(state, gone, editor.model.discovery_complete):
			if not row.get_text(LoadOrderTree.COL_NAME).ends_with(" ⚠"):
				row.set_text(LoadOrderTree.COL_NAME, row.get_text(LoadOrderTree.COL_NAME) + " ⚠")
			row.set_custom_color(LoadOrderTree.COL_NAME, Color("e8b85a"))
		row.set_metadata(0, index)
		if editor._selected_keys.has(key) or (editor._selected_keys.is_empty() and index == editor._selected):
			row.select(LoadOrderTree.COL_NAME)
	if not fixed.is_empty():
		_base_details(editor, fixed[0], fixed[1])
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
	for record: Dictionary in available:
		var info: Dictionary = ManagerState.object(by_key.get(str(record.get("key", ""))))
		info.merge(record, false)
		editor.extras.icons.request(str(record.get("key", "")), str(info.get("root", "")), icon_name(info))
	apply_add_icons(editor)


## The base games' icons and file counts, when their rows are listed.
func _base_details(editor: LoadOrderEditor, base: TreeItem, expansion: TreeItem) -> void:
	var game_root: String = editor.model.game_root()
	# Steam's sweaw.exe / swfoc.exe are small launcher stubs with no icon resource (real run 11-30); the game exe
	# next to them, StarWarsG.exe, carries it. The first file that gives an icon wins.
	for pair: Array in [[expansion, FOC, editor.model.mods_dir().get_base_dir()], [base, EAW, game_root.path_join("GameData")]]:
		var game_row: TreeItem = pair[0]
		var key: String = pair[1]
		if not game_root.is_empty():
			var folder: String = pair[2]
			var launcher: String = "swfoc.exe" if key == FOC else "sweaw.exe"
			editor.extras.icons.request_files(key, PackedStringArray([folder.path_join(launcher), folder.path_join("StarWarsG.exe")]))
		_fixed_icon(editor, game_row, key, game_row.get_text(LoadOrderTree.COL_NAME))
	var indexed: bool = editor.model.conflicts != null and editor.model.conflicts.available()
	if not editor.dirty and not indexed:
		_file_flags(expansion, editor.model.file_conflicts, "expansion")
		_file_flags(base, editor.model.file_conflicts, "base")


## The list's own two headings (the player's separators sit under "Mods"): a dark band that takes no click.
func _section(editor: LoadOrderEditor, root: TreeItem, title: String) -> void:
	var row: TreeItem = editor._row(root, "", "", "")
	row.set_text(0, title)
	row.set_expand_right(0, true)
	row.set_selectable(0, false)
	row.set_selectable(LoadOrderTree.COL_NAME, false)
	for column: int in editor._tree.columns:
		row.set_custom_bg_color(column, SECTION_BAND)


## A separator heading; the one over the ungrouped mods is only drawn, so it takes no click.
func _heading(editor: LoadOrderEditor, root: TreeItem, separator: Dictionary) -> void:
	var id: String = str(separator.get("id", ""))
	var loose: bool = separator.get("loose", false) == true
	var heading: TreeItem = editor._row(root, "", "", "")
	var collapsed: bool = editor.extras.collapsed.get(id, false) == true
	heading.set_text(0, ("> " if collapsed else "v ") + str(separator.get("label", "")))
	heading.set_tooltip_text(0, "" if loose else "Enter or double-click to collapse / expand this group.")
	heading.set_text(LoadOrderTree.COL_SOURCE, "")
	heading.set_metadata(0, {"separator": id, "loose": loose})
	heading.set_selectable(0, not loose)
	heading.set_selectable(LoadOrderTree.COL_NAME, false)
	heading.set_expand_right(0, true)
	if loose:
		heading.set_custom_color(0, Color(1, 1, 1, 0.65))
	elif id == editor._selected_separator:
		heading.select(0)


## Revised is part of every game: a fixed row with no switch.
func _revised_row(editor: LoadOrderEditor, root: TreeItem) -> void:
	if not (editor.model.client.has_capability("settings.set_builtin_layer") and ModsServiceClient._protocol_of(editor.model.client.hello_result).y >= 8):
		return
	for info: Dictionary in editor.model.layer_rows:
		if info.get("key") != "builtin:revised" or info.get("kind") != "builtin":
			continue
		var builtin: TreeItem = editor._row(root, str(info.get("name", "Revised")), "built-in", "")
		builtin.set_metadata(0, "builtin:revised")
		builtin.set_tooltip_text(LoadOrderTree.COL_NAME, "Always on. Version: " + AboutText.version_cell(info.get("version")))
		# Same icon-file rules as a mod (owner 12-01): an .ico, then named pictures, in Revised/ and Revised/Data.
		# The grey "R" placeholder stays only when nothing is found (or the folder is missing: root null).
		editor.extras.icons.request(REVISED, revised_root(info))
		_fixed_icon(editor, builtin, REVISED, "Revised")
		if info.get("state") == "missing":
			builtin.set_text(LoadOrderTree.COL_NAME, builtin.get_text(LoadOrderTree.COL_NAME) + " ⚠")
			builtin.set_custom_color(LoadOrderTree.COL_NAME, Color("e8b85a"))
			builtin.set_tooltip_text(LoadOrderTree.COL_NAME, builtin.get_tooltip_text(LoadOrderTree.COL_NAME) + "\n" + str(info.get("note", "")))
		return


## Icon before the name, in a column of its own that never takes the selection highlight: the mod's own picture when it has one, else the initials tile.
## Asking is free after the first time; nothing here reads a file.
func _icon(editor: LoadOrderEditor, row: TreeItem, key: String, info: Dictionary) -> void:
	editor.extras.icons.request(key, str(info.get("root", "")), icon_name(info))
	row.set_icon_max_width(LoadOrderTree.COL_ICON, ModIconStore.SMALL)
	row.set_icon(LoadOrderTree.COL_ICON, editor.extras.icons.small_texture(key, row.get_text(LoadOrderTree.COL_NAME)))
	row.set_metadata(LoadOrderTree.COL_ICON, key)


## The built-in Revised row's folder from its service row; "" when the service sends none (missing folder).
static func revised_root(info: Dictionary) -> String:
	var root: Variant = info.get("root")
	return str(root) if root is String else ""


## Base rows and the built-in Revised row: a fixed key (the game's exe icon once read, else its tile).
func _fixed_icon(editor: LoadOrderEditor, row: TreeItem, key: String, label: String) -> void:
	row.set_icon_max_width(LoadOrderTree.COL_ICON, ModIconStore.SMALL)
	row.set_icon(LoadOrderTree.COL_ICON, editor.extras.icons.small_texture(key, label))
	row.set_metadata(LoadOrderTree.COL_ICON, key)


func apply_icons(editor: LoadOrderEditor) -> void:
	var row: TreeItem = editor._tree.get_root().get_first_child() if editor._tree.get_root() != null else null
	while row != null:
		var key: Variant = row.get_metadata(LoadOrderTree.COL_ICON)
		if key is String:
			row.set_icon(LoadOrderTree.COL_ICON, editor.extras.icons.small_texture(str(key), row.get_text(LoadOrderTree.COL_NAME)))
		row = row.get_next()
	apply_add_icons(editor)


## The Add-layer picker shows the same 24 px icon (or tile) left of each name, straight from the icon store's
## memory: opening the picker reads nothing from disk.
func apply_add_icons(editor: LoadOrderEditor) -> void:
	editor._add.add_theme_constant_override("icon_max_width", ModIconStore.SMALL)
	var popup: PopupMenu = editor._add.get_popup()
	popup.add_theme_constant_override("icon_max_width", ModIconStore.SMALL)
	narrow_hover(popup)
	var count: int = mini(editor._add.item_count, editor._available.size())
	for index: int in count:
		var key: String = str(editor._available[index].get("key", ""))
		editor._add.set_item_icon(index, editor.extras.icons.small_texture(key, editor._add.get_item_text(index)))


## The popup's hover / keyboard-focus bar starts at the name, not at the icon: the shared theme's bar, pulled in
## from the left by the item padding, the icon's width and the gap before the text. (The bar is theme-drawn for the whole item; a
## negative expand margin is the smallest way to shorten it without owning the popup's drawing.)
static func hover_inset(popup: PopupMenu) -> int:
	return popup.get_theme_constant("item_start_padding") + ModIconStore.SMALL + popup.get_theme_constant("h_separation")


static func narrow_hover(popup: PopupMenu) -> void:
	popup.remove_theme_stylebox_override("hover")
	var bar: StyleBoxFlat = popup.get_theme_stylebox("hover") as StyleBoxFlat
	if bar == null:
		return
	bar = bar.duplicate() as StyleBoxFlat
	bar.expand_margin_left = -float(hover_inset(popup))
	popup.add_theme_stylebox_override("hover", bar)


## The hint for a row still showing the "Workshop item <id>" fallback, else "".
static func unnamed_hint(key: String, shown: String) -> String:
	var id: String = LayerNames.workshop_id(key)
	return UNNAMED_HINT if not id.is_empty() and shown == "Workshop item " + id else ""


static func icon_name(info: Dictionary) -> String:
	return ModinfoView.icon(info)


static func _file_flags(row: TreeItem, files: FileConflictsModel, key: String) -> void:
	if files == null:
		return
	var totals: Dictionary = files.layer_totals(key)
	if totals.is_empty():
		return
	if int(str(totals.get("wins", 0))) > 0 or int(str(totals.get("loses", 0))) > 0:
		row.set_text(LoadOrderTree.COL_NAME, row.get_text(LoadOrderTree.COL_NAME) + " ⚠")
		row.set_custom_color(LoadOrderTree.COL_NAME, Color("e8b85a"))
	row.set_tooltip_text(LoadOrderTree.COL_SOURCE, FileConflictsModel.flags(totals) + "\n" + FileConflictsModel.counts_text(totals))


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
	if missing.size() > 1:
		return "%s are no longer installed. The missing mods stay in your order until you remove them." % ", ".join(missing)
	return "" if missing.is_empty() else "%s is no longer installed. The missing mod stays in your order until you remove it." % ", ".join(missing)


static func _source(key: String, info: Dictionary) -> String:
	if key.begins_with("workshop:"):
		return "Workshop"
	var kind: String = str(info.get("kind", ""))
	if kind.is_empty():
		return "Local"
	# Sentence case as in mock-up v7: "mods-folder" reads "Mods folder", not "Mods Folder".
	var words: String = kind.replace("-", " ").replace("_", " ")
	return words.left(1).to_upper() + words.substr(1)

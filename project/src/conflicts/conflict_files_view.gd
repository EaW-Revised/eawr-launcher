class_name ConflictFilesView
extends VBoxContainer
## The Conflicts tab's file view of one mod (game#10289): "Files of" and "Against" pickers, one filter for all
## sections, "Hide identical copies", and one tree with the sections Wins over / Loses to / Never read / No
## conflicts. It opens, plays and patches nothing itself: it says what the player asked for.

signal layer_picked(key: String)
signal open_requested(path: String, layer: String)
## `files` is an Array of {path, copy_id, size}: the shown row's own copy of each.
signal patch_requested(files: Array[Dictionary])
signal play_requested(path: String, layer: String, used: bool)

const TITLES: Dictionary = {"wins": "Wins over", "loses": "Loses to", "dead": "Never read", "only": "No conflicts"}
const SIGNS: Dictionary = {"wins": "+", "loses": "-", "dead": "-", "only": ""}
const TONES: Dictionary = {"wins": Color("8fe3b0"), "loses": Color("ffaaaa"), "dead": Color("ffaaaa"), "only": Color("e0e0e0")}
## Under this width the "Why" column is left out; the tooltip keeps the reason.
const WIDE: float = 700.0
## Most file rows built for one filter before the player is asked to narrow it.
const MOST_ROWS: int = 2000
const RATIOS: Array[int] = [6, 1, 3, 4]

var source: ConflictSource
var layer: String = ""
var files_of: MiddleOptionButton = MiddleOptionButton.new()
var against: MiddleOptionButton = MiddleOptionButton.new()
var filter: LineEdit = LineEdit.new()
var hide_identical: CheckBox = CheckBox.new()
var tree: Tree = Tree.new()
var patch: Button = Button.new()
var note: Label = Label.new()
var menu: PopupMenu = PopupMenu.new()
## Folders the player opened or closed, by section and path: kept while the filter and the width change.
var _opened: Dictionary = {}
var _wide: bool = false
var _rows_left: int = 0


func _init() -> void:
	var head: HFlowContainer = HFlowContainer.new()
	for pair: Array in [["Files of", files_of], ["Against", against]]:
		var label: Label = Label.new()
		label.text = str(pair[0])
		var box: HBoxContainer = HBoxContainer.new()
		box.add_child(label)
		var picker: MiddleOptionButton = pair[1]
		picker.custom_minimum_size.x = 170
		box.add_child(picker)
		head.add_child(box)
	filter.placeholder_text = "Filter all sections"
	filter.clear_button_enabled = true
	filter.custom_minimum_size.x = 180
	filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(filter)
	hide_identical.text = "Hide identical copies"
	head.add_child(hide_identical)
	add_child(head)
	tree.hide_root = true
	tree.select_mode = Tree.SELECT_MULTI
	tree.allow_rmb_select = true
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.custom_minimum_size.y = 120
	add_child(tree)
	var foot: HBoxContainer = HBoxContainer.new()
	patch.text = "Edit as patch"
	patch.disabled = true
	foot.add_child(patch)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.add_child(note)
	add_child(foot)
	add_child(menu)
	files_of.item_selected.connect(func(index: int) -> void:
		var key: String = str(files_of.get_item_metadata(index))
		show_layer(key)
		layer_picked.emit(key))
	against.item_selected.connect(func(_index: int) -> void: refresh())
	filter.text_changed.connect(func(_text: String) -> void: refresh())
	hide_identical.toggled.connect(func(_on: bool) -> void: refresh())
	tree.item_activated.connect(activate_selected)
	tree.multi_selected.connect(func(_item: TreeItem, _column: int, _on: bool) -> void: _selection_changed.call_deferred())
	tree.item_collapsed.connect(_collapsed)
	tree.item_mouse_selected.connect(func(position_in_tree: Vector2, button: int) -> void:
		if button == MOUSE_BUTTON_RIGHT:
			popup_menu(tree.global_position + position_in_tree))
	patch.pressed.connect(func() -> void: patch_requested.emit(selected_files()))
	menu.id_pressed.connect(_menu_picked)
	resized.connect(func() -> void:
		if (size.x >= WIDE) != _wide:
			refresh())


func bind(data: ConflictSource) -> void:
	source = data
	source.changed.connect(func() -> void: show_layer(layer))


## Shows `key`'s files; the filter, the pickers and the toggle stay.
func show_layer(key: String) -> void:
	if source == null:
		return
	var keys: Array[String] = source.layers()
	if not keys.has(key):
		key = keys.back() if not keys.is_empty() else ""
	if key != layer:
		_opened.clear()
		note.text = ""
	layer = key
	files_of.clear()
	for listed: String in keys:
		files_of.add_item(source.layer_name(listed))
		files_of.set_item_metadata(files_of.item_count - 1, listed)
		if listed == layer:
			files_of.select(files_of.item_count - 1)
	var wanted: String = against_key()
	var met: Dictionary = {}
	for section: String in ConflictSource.SECTIONS:
		for entry: Dictionary in source.entries(layer, section):
			var other: String = str(entry.get("other", ""))
			if not other.is_empty() and other != layer:
				met[other] = true
	against.clear()
	against.add_item("any mod")
	against.set_item_metadata(0, "")
	for other: String in met:
		against.add_item(source.layer_name(other))
		against.set_item_metadata(against.item_count - 1, other)
		if other == wanted:
			against.select(against.item_count - 1)
	files_of.refit()
	against.refit()
	refresh()


func against_key() -> String:
	return str(against.get_item_metadata(against.selected)) if against.selected >= 0 else ""


func refresh() -> void:
	tree.clear()
	_wide = size.x >= WIDE
	tree.columns = 4 if _wide else 3
	tree.column_titles_visible = true
	var titles: PackedStringArray = ["File", "", "Other mod", "Why"]
	for column: int in tree.columns:
		tree.set_column_title(column, titles[column])
		tree.set_column_expand(column, column != 1)
		tree.set_column_clip_content(column, true)
		tree.set_column_expand_ratio(column, RATIOS[column])
	tree.set_column_custom_minimum_width(1, 96)
	patch.disabled = true
	patch.text = "Edit as patch"
	if source == null or layer.is_empty():
		return
	var root: TreeItem = tree.create_item()
	var filtering: bool = not filter.text.strip_edges().is_empty()
	_rows_left = MOST_ROWS
	for section: String in ConflictSource.SECTIONS:
		var rows: Array[Dictionary] = ConflictTree.filtered(source.entries(layer, section), filter.text, against_key(),
			hide_identical.button_pressed, source)
		if section == "only" and not against_key().is_empty():
			rows.clear()
		var item: TreeItem = tree.create_item(root)
		item.set_text(0, str(TITLES[section]))
		item.set_text(1, count_text(section, rows.size()) + (" file" if rows.size() == 1 else " files"))
		if not rows.is_empty():
			item.set_custom_color(1, tone(section))
		item.set_metadata(0, {"section": section, "node": ConflictTree.build(rows)})
		var open: bool = not rows.is_empty() and (filtering or _opened.get(section, section != "only") == true)
		item.collapsed = true
		if not rows.is_empty():
			tree.create_item(item) # a stand-in until the section is opened
			if open:
				_fill(item)
				item.collapsed = false


static func tone(section: String) -> Color:
	var color: Color = TONES[section]
	return color


static func count_text(section: String, count: int) -> String:
	return (str(SIGNS[section]) if count > 0 else "") + CountText.grouped(count)


## The files of the selected rows, folders and sections included, as FileActions takes them.
func selected_files() -> Array[Dictionary]:
	var found: Dictionary = {}
	var item: TreeItem = tree.get_next_selected(null)
	while item != null:
		var meta: Dictionary = ManagerState.object(item.get_metadata(0))
		if meta.has("entry"):
			var picked: Dictionary = meta["entry"]
			found[str(picked.get("path", ""))] = picked
		elif meta.has("node"):
			var node: ConflictTree = meta["node"]
			for entry: Dictionary in node.all_files():
				found[str(entry.get("path", ""))] = entry
		item = tree.get_next_selected(item)
	var result: Array[Dictionary] = []
	for path: String in found:
		var chosen: Dictionary = found[path]
		result.append({"path": path, "copy_id": str(chosen.get("copy_id", "")), "size": chosen.get("size", 0)})
	return result


## Double-click or Enter: a file opens, a folder or section turns over.
func activate_selected() -> void:
	var item: TreeItem = tree.get_selected()
	if item == null:
		return
	var meta: Dictionary = ManagerState.object(item.get_metadata(0))
	if meta.has("entry"):
		var path: String = str(ManagerState.object(meta["entry"]).get("path", ""))
		if is_sound(path):
			play_requested.emit(path, layer, true)
		else:
			open_requested.emit(path, layer)
	elif meta.has("node"):
		item.collapsed = not item.collapsed


static func is_sound(path: String) -> bool:
	return path.get_extension().to_lower() in ["wav", "mp3"]


func popup_menu(at: Vector2) -> void:
	var files: Array[Dictionary] = selected_files()
	if files.is_empty():
		return
	menu.clear()
	if files.size() == 1 and is_sound(str(files[0]["path"])):
		menu.add_item("Play used copy", 1)
		menu.add_item("Play other copy", 2)
	menu.add_item("Edit as patch", 0)
	menu.position = Vector2i(at)
	menu.popup()


func _menu_picked(id: int) -> void:
	var files: Array[Dictionary] = selected_files()
	if files.is_empty():
		return
	if id == 0:
		patch_requested.emit(files)
	else:
		play_requested.emit(str(files[0]["path"]), layer, id == 1)


func _selection_changed() -> void:
	var count: int = selected_files().size()
	patch.disabled = count == 0
	patch.text = "Edit as patch (%s files)" % CountText.grouped(count) if count > 1 else "Edit as patch"


func _collapsed(item: TreeItem) -> void:
	var meta: Dictionary = ManagerState.object(item.get_metadata(0))
	if not meta.has("node"):
		return
	var node: ConflictTree = meta["node"]
	var key: String = str(meta["section"]) if node.path.is_empty() else str(meta["section"]) + "/" + node.path
	if filter.text.strip_edges().is_empty():
		_opened[key] = not item.collapsed
	if not item.collapsed:
		_fill(item)


## Builds a folder's rows the first time it is open: a layer can hold tens of thousands of files.
func _fill(item: TreeItem) -> void:
	var meta: Dictionary = ManagerState.object(item.get_metadata(0))
	if meta.get("filled", false) == true:
		return
	meta["filled"] = true
	item.set_metadata(0, meta)
	for child: TreeItem in item.get_children():
		child.free()
	var node: ConflictTree = meta["node"]
	var section: String = meta["section"]
	var filtering: bool = not filter.text.strip_edges().is_empty()
	for folder: ConflictTree in node.shown_folders():
		var row: TreeItem = tree.create_item(item)
		var archive: bool = not folder.archive_reason.is_empty()
		row.set_text(0, _fitted(folder.name, row))
		row.set_text(1, count_text(section, folder.count))
		row.set_custom_color(1, tone(section))
		row.set_text(2, folder.other_text(source))
		var tip: String = folder.path.trim_prefix("meg:") + "\n" + count_text(section, folder.count) + (" file" if folder.count == 1 else " files")
		if archive:
			tip = "%s: whole archive, not used: %s\n%s" % [folder.name, folder.archive_reason, tip.get_slice("\n", 1)]
			if _wide:
				row.set_text(3, "whole archive, not used: " + folder.archive_reason)
		_tooltips(row, tip)
		row.set_metadata(0, {"section": section, "node": folder})
		row.collapsed = true
		tree.create_item(row)
		if filtering or _opened.get(section + "/" + folder.path, folder.starts_open()) == true:
			if _rows_left > 0:
				_fill(row)
				row.collapsed = false
	for entry: Dictionary in node.files:
		if _rows_left <= 0:
			note.text = "More files than can be listed: narrow the filter."
			return
		_rows_left -= 1 if filtering else 0
		var row: TreeItem = tree.create_item(item)
		var path: String = str(entry.get("path", ""))
		var other: String = str(entry.get("other", ""))
		var shown: String = source.layer_name(other) if not other.is_empty() else ""
		var reason: String = str(entry.get("reason", ""))
		row.set_text(0, _fitted(path.get_file(), row))
		row.set_text(2, shown)
		if _wide and str(entry.get("archive", "")).is_empty():
			row.set_text(3, reason)
		var lines: PackedStringArray = PackedStringArray([path])
		for line: String in [shown, reason]:
			if not line.is_empty():
				lines.append(line)
		lines.append("Double-click or Enter to " + ("play" if is_sound(path) else "compare"))
		_tooltips(row, "\n".join(lines))
		row.set_metadata(0, {"section": section, "entry": entry})


func _tooltips(row: TreeItem, text: String) -> void:
	for column: int in tree.columns:
		row.set_tooltip_text(column, text)


## Cuts a name to the room column 0 has at this depth.
func _fitted(text: String, row: TreeItem) -> String:
	var depth: int = 0
	var parent: TreeItem = row.get_parent()
	while parent != null:
		depth += 1
		parent = parent.get_parent()
	var room: float = maxf(size.x, 520.0) * (0.42 if _wide else 0.56) - depth * 22.0
	return ConflictTree.middle(text, maxi(14, int(room / 8.0)))

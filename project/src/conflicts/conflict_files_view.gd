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
## The selected rows changed (once per frame).
signal selection_changed()

## Under this width the "Why" column is left out; the tooltip keeps the reason.
const WIDE: float = 700.0
## Folders and files opened by themselves (all folders, while a filter is set) stop after this many rows.
const MOST_ROWS: int = 2000
## Files shown in one folder before "Show more".
const FOLDER_ROWS: int = 500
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
## Shown while the index is missing and the order is saved: the load check never starts by itself.
var run_check: Button = Button.new()
var menu: PopupMenu = PopupMenu.new()
## Folders the player opened or closed, by section and path: kept while the filter and the width change.
var _opened: Dictionary = {}
var _wide: bool = false
var _rows_left: int = 0
## Above 0 while the tree is being built: item_collapsed then is not the player.
var _building: int = 0
var _selection_queued: bool = false
var _filter_timer: Timer = Timer.new()
var _fit_timer: Timer = Timer.new()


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
	hide_identical.button_pressed = true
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
	run_check.text = "Run load check"
	run_check.visible = false
	foot.add_child(run_check)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	foot.add_child(note)
	add_child(foot)
	add_child(menu)
	for timer: Timer in [_filter_timer, _fit_timer]:
		timer.one_shot = true
		timer.wait_time = 0.15
		add_child(timer)
	_filter_timer.timeout.connect(refresh)
	_fit_timer.timeout.connect(_refit)
	files_of.item_selected.connect(func(index: int) -> void:
		var key: String = str(files_of.get_item_metadata(index))
		show_layer(key)
		layer_picked.emit(key))
	against.item_selected.connect(func(_index: int) -> void: refresh())
	filter.text_changed.connect(func(_text: String) -> void: _soon(_filter_timer, refresh))
	hide_identical.toggled.connect(func(_on: bool) -> void: refresh())
	tree.item_activated.connect(activate_selected)
	tree.multi_selected.connect(func(_item: TreeItem, _column: int, _on: bool) -> void: _queue_selection())
	tree.item_collapsed.connect(_collapsed)
	tree.gui_input.connect(func(event: InputEvent) -> void: ConflictKeys.handle(tree, event))
	tree.item_mouse_selected.connect(func(_at: Vector2, button: int) -> void:
		if button == MOUSE_BUTTON_RIGHT:
			popup_menu())
	patch.pressed.connect(func() -> void: patch_requested.emit(selected_files()))
	menu.id_pressed.connect(_menu_picked)
	resized.connect(func() -> void:
		if (size.x >= WIDE) != _wide:
			refresh()
		else:
			_soon(_fit_timer, _refit))
	visibility_changed.connect(func() -> void:
		if is_visible_in_tree():
			_soon(_fit_timer, _refit))


## Later (a quiet moment of typing or resizing); at once when not in a scene.
func _soon(timer: Timer, then: Callable) -> void:
	if timer.is_inside_tree():
		timer.start()
	else:
		then.call()


func bind(data: ConflictSource) -> void:
	source = data
	source.changed.connect(func() -> void: show_layer(layer))


## Names the row to show on the next show_layer, without building anything.
func expect(key: String) -> void:
	if key != layer:
		_opened.clear()
		note.text = ""
	layer = key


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
	ConflictLook.patch_button(patch, 0)
	if source == null or layer.is_empty():
		return
	var root: TreeItem = tree.create_item()
	var filtering: bool = not filter.text.strip_edges().is_empty()
	_rows_left = MOST_ROWS
	_building += 1
	for section: String in ConflictSource.SECTIONS:
		var rows: Array[Dictionary] = ConflictTree.filtered(source.entries(layer, section), filter.text, against_key(),
			hide_identical.button_pressed, source)
		if section == "only" and not against_key().is_empty():
			rows.clear()
		var item: TreeItem = tree.create_item(root)
		item.set_text(0, str(ConflictLook.TITLES[section]))
		item.set_text(1, ConflictLook.count_text(section, rows.size()) + ConflictLook.files_text(rows.size()))
		if not rows.is_empty():
			item.set_custom_color(1, ConflictLook.tone(section))
		var state: String = source.state(layer, section)
		if not state.is_empty() or (rows.is_empty() and hide_identical.button_pressed):
			ConflictLook.say_empty(item, state, ConflictTree.filtered(source.entries(layer, section), filter.text, against_key(), false, source).size())
		item.set_metadata(0, {"section": section, "node": ConflictTree.build(rows)})
		var open: bool = not rows.is_empty() and (filtering or _opened.get(section, section != "only") == true)
		item.collapsed = true
		if not rows.is_empty():
			tree.create_item(item) # a stand-in until the section is opened
			if open:
				_fill(item)
				item.collapsed = false
	_building -= 1


## The files of the selected rows, folders and sections included, as FileActions takes them.
func selected_files() -> Array[Dictionary]:
	var found: Dictionary = {}
	var item: TreeItem = tree.get_next_selected(null)
	while item != null:
		var meta: Dictionary = ManagerState.object(item.get_metadata(0))
		if meta.has("entry") or meta.has("change_of"):
			var picked: Dictionary = meta.get("entry", meta.get("change_of"))
			found[str(picked.get("path", ""))] = picked
		elif meta.has("node"):
			var node: ConflictTree = meta["node"]
			for entry: Dictionary in node.all_files():
				found[str(entry.get("path", ""))] = entry
		item = tree.get_next_selected(item)
	var result: Array[Dictionary] = []
	for path: String in found:
		var chosen: Dictionary = found[path]
		result.append({"path": path, "copy_id": str(chosen.get("copy_id", "")), "size": chosen.get("size", 0),
			"patched": not PatchWords.patches(chosen).is_empty()})
	return result


## Double-click or Enter: a file opens, a folder or section turns over.
func activate_selected() -> void:
	var item: TreeItem = tree.get_selected()
	if item == null:
		return
	var meta: Dictionary = ManagerState.object(item.get_metadata(0))
	if meta.has("entry") or meta.has("change_of"):
		var path: String = str(ManagerState.object(meta.get("entry", meta.get("change_of"))).get("path", ""))
		open_requested.emit(path, layer)
	elif meta.has("node"):
		item.collapsed = not item.collapsed
	elif meta.has("more"):
		_show_more.call_deferred(item.get_parent()) # not while the tree handles the double-click


## At the pointer: in the window's own coordinates when the menu is embedded, on the screen when it is not (a popped-out tab area).
func popup_menu() -> void:
	var files: Array[Dictionary] = selected_files()
	if files.is_empty():
		return
	menu.clear()
	if files.size() == 1 and ConflictLook.is_sound(str(files[0]["path"])):
		menu.add_item("Play used copy", 1)
		menu.add_item("Play other copy", 2)
	menu.add_item("Edit as patch", 0)
	menu.position = Vector2i(get_global_mouse_position()) if menu.is_embedded() else DisplayServer.mouse_get_position()
	menu.popup()


func _menu_picked(id: int) -> void:
	var files: Array[Dictionary] = selected_files()
	if files.is_empty():
		return
	if id == 0:
		patch_requested.emit(files)
	else:
		play_requested.emit(str(files[0]["path"]), layer, id == 1)


## Many rows can change in one click: the label is worked out once.
func _queue_selection() -> void:
	if not _selection_queued:
		_selection_queued = true
		_selection_changed.call_deferred()


func _selection_changed() -> void:
	_selection_queued = false
	selection_changed.emit()
	ConflictLook.patch_button(patch, selected_files().size())


func _collapsed(item: TreeItem) -> void:
	if _building > 0:
		return
	var meta: Dictionary = ManagerState.object(item.get_metadata(0))
	if meta.has("entry"):
		_opened[PatchChanges.key(str(meta["section"]), ManagerState.object(meta["entry"]))] = not item.collapsed
	if not meta.has("node"):
		return
	var node: ConflictTree = meta["node"]
	var key: String = str(meta["section"]) if node.path.is_empty() else str(meta["section"]) + "/" + node.path
	if filter.text.strip_edges().is_empty():
		_opened[key] = not item.collapsed
	if not item.collapsed:
		# Not now: the tree refuses new rows while it handles the click that opened this one (game#215).
		_open_later.call_deferred(item)


## Fills a folder that was just opened, once the tree is done with the click that opened it.
func _open_later(item: TreeItem) -> void:
	if is_instance_valid(item) and not item.collapsed:
		_rows_left = MOST_ROWS
		_fill(item)


func _show_more(folder: TreeItem) -> void:
	var meta: Dictionary = ManagerState.object(folder.get_metadata(0))
	meta["limit"] = int(str(meta.get("limit", FOLDER_ROWS))) + FOLDER_ROWS
	meta["filled"] = false
	folder.set_metadata(0, meta)
	_rows_left = MOST_ROWS
	_fill(folder)


## Builds a folder's rows the first time it is open: a layer can hold tens of thousands of files.
func _fill(item: TreeItem) -> void:
	_building += 1
	_fill_rows(item)
	_building -= 1


func _fill_rows(item: TreeItem) -> void:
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
		row.set_text(0, ConflictLook.fitted(folder.name, row, size.x, _wide))
		row.set_metadata(1, folder.name)
		row.set_text(1, ConflictLook.count_text(section, folder.count))
		row.set_custom_color(1, ConflictLook.tone(section))
		row.set_text(2, folder.other_text(source))
		var tip: String = folder.path.trim_prefix("meg:") + "\n" + ConflictLook.count_text(section, folder.count) + ConflictLook.files_text(folder.count)
		if archive:
			tip = "%s: whole archive, not used: %s\n%s" % [folder.name, folder.archive_reason, tip.get_slice("\n", 1)]
			if _wide:
				row.set_text(3, "whole archive, not used: " + folder.archive_reason)
		ConflictLook.tooltips(row, tip)
		row.set_metadata(0, {"section": section, "node": folder})
		row.collapsed = true
		tree.create_item(row)
		if filtering or _opened.get(section + "/" + folder.path, folder.starts_open()) == true:
			if _rows_left > 0:
				_fill(row)
				row.collapsed = false
	var limit: int = int(str(meta.get("limit", FOLDER_ROWS)))
	for index: int in mini(node.files.size(), limit):
		var entry: Dictionary = node.files[index]
		_rows_left -= 1
		var row: TreeItem = tree.create_item(item)
		var path: String = str(entry.get("path", ""))
		var other: String = str(entry.get("other", ""))
		var shown: String = source.layer_name(other) if not other.is_empty() else ""
		var reason: String = str(entry.get("reason", ""))
		row.set_text(0, ConflictLook.fitted(path.get_file(), row, size.x, _wide))
		row.set_metadata(1, path.get_file())
		row.set_text(2, shown)
		if _wide and str(entry.get("archive", "")).is_empty():
			row.set_text(3, reason)
		var lines: PackedStringArray = PackedStringArray([path])
		for line: String in [ConflictLook.who_text(section, shown, entry), reason]:
			if not line.is_empty():
				lines.append(line)
		lines.append("Double-click or Enter to compare" + (" and play" if ConflictLook.is_sound(path) else ""))
		ConflictLook.tooltips(row, "\n".join(lines))
		row.set_metadata(0, {"section": section, "entry": entry})
		if PatchWords.patched(entry):
			_rows_left -= PatchChanges.add(self, row, section, entry)
	if node.files.size() > limit:
		var more: TreeItem = tree.create_item(item)
		more.set_text(0, "Show %s more files (double-click or Enter)" % CountText.grouped(mini(FOLDER_ROWS, node.files.size() - limit)))
		more.set_custom_color(0, Color(0.7, 0.85, 1))
		more.set_metadata(0, {"more": true})


## Cuts the names again for the width they have now (after the window or the split changed).
func _refit() -> void:
	ConflictLook.refit(tree.get_root(), size.x, _wide)

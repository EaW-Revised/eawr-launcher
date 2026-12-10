class_name OrderListTools
extends RefCounted
## Presentation-only list tools; no dependency decisions or writes to installed mods.

const NO_FOLDER: String = "This mod is not installed: there is no folder to open"
## Context menu entries that write the profile (rename, remove, collapse/expand saves the list state): off while it is
## locked (its game is starting or running, or the manager is busy). The others only open things and stay on.
const EDIT_ACTIONS: Array[int] = [0, 3, 4]

var editor: LoadOrderEditor
var details: TextEdit
var technical: Button
var technical_text: String = ""
var icons: ModIconStore = ModIconStore.new()
var _chains: ChainParents
var picture: TextureRect
var picture_name: Label
var picture_note: Label
var picture_priority: Label
var menu: PopupMenu
var exchange: AcceptDialog
var text: TextEdit
var files: FileDialog
var importing: bool = false
var collapsed: Dictionary = {}


func _init(owner_editor: LoadOrderEditor) -> void:
	editor = owner_editor
	details = editor.get_node("%LayerDetails") as TextEdit
	MonoFont.apply(details)
	details.add_theme_color_override("font_readonly_color", details.get_theme_color("font_color"))
	_build_picture_header()
	technical = Button.new()
	technical.text = "Technical ▸"
	technical.flat = true
	technical.modulate = Color(1, 1, 1, 0.65)
	technical.toggle_mode = true
	technical.toggled.connect(func(_pressed: bool) -> void: show_details())
	details.get_parent().add_child(technical)
	editor.add_child(icons)
	icons.icon_ready.connect(func(_key: String) -> void:
		editor.rows_view.apply_icons(editor)
		refresh_picture())
	menu = PopupMenu.new()
	editor.add_child(menu)
	for title: String in ["Rename display name", "Open mod folder", "Open Workshop page", "Remove from profile", "Collapse / expand separator"]:
		menu.add_item(title)
	menu.id_pressed.connect(_context_action)
	editor._tree.item_activated.connect(func() -> void: editor.tree_action(_context_action.bind(4)))
	editor._tree.item_mouse_selected.connect(func(position: Vector2, button: int) -> void:
		if button == MOUSE_BUTTON_RIGHT:
			popup(position))
	editor._tree.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventKey:
			var key: InputEventKey = event
			if key.pressed and (key.keycode == KEY_MENU or (key.shift_pressed and key.keycode == KEY_F10)):
				popup(Vector2.ZERO))
	exchange = AcceptDialog.new()
	exchange.title = "modlist.txt"
	exchange.add_button("Read file…", false, "read")
	exchange.add_button("Save export to user-data", false, "write")
	files = FileDialog.new()
	files.access = FileDialog.ACCESS_FILESYSTEM
	files.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	files.filters = PackedStringArray(["*.txt ; Mod list"])
	files.use_native_dialog = false
	editor.add_child(files)
	files.file_selected.connect(func(path: String) -> void:
		if FileAccess.get_file_as_bytes(path).size() > 1048576:
			editor.model.show_error("modlist.txt exceeds the 1 MiB import limit.")
			return
		text.text = FileAccess.get_file_as_string(path))
	exchange.custom_action.connect(func(action: String) -> void:
		if action == "read":
			files.popup_centered_ratio(0.7)
		elif action == "write":
			var folder: String = "user://launcher/exports"
			var error: Error = DirAccess.make_dir_recursive_absolute(folder)
			var path: String = folder.path_join(str(editor.draft.get("id", "")).sha256_text() + "-modlist.txt")
			var file: FileAccess = FileAccess.open(path, FileAccess.WRITE) if error == OK else null
			if file == null:
				editor.model.show_error("Could not export modlist.txt to user-data.")
			else:
				file.store_string(ModlistFormat.encode(ManagerState.rows(editor.draft.get("layers")), ManagerState.rows(editor.draft.get("separators"))))
				file.close()
				editor.model.show_error("Exported modlist.txt to " + ProjectSettings.globalize_path(path)))
	exchange.size = Vector2i(700, 430)
	text = TextEdit.new()
	text.custom_minimum_size = Vector2(660, 350)
	text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	exchange.add_child(text)
	editor.add_child(exchange)
	exchange.confirmed.connect(func() -> void:
		if importing:
			import_text(text.text))



func _build_picture_header() -> void:
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	picture = TextureRect.new()
	picture.custom_minimum_size = Vector2(ModIconStore.LARGE, ModIconStore.LARGE)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	header.add_child(picture)
	var texts: VBoxContainer = VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picture_name = Label.new()
	picture_name.add_theme_font_size_override("font_size", 18)
	picture_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	picture_note = Label.new()
	picture_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	picture_note.modulate = Color(1, 1, 1, 0.65)
	picture_priority = Label.new()
	picture_priority.modulate = Color(1, 1, 1, 0.65)
	texts.add_child(picture_name)
	texts.add_child(picture_note)
	texts.add_child(picture_priority)
	header.add_child(texts)
	header.visible = false
	details.get_parent().add_child(header)
	details.get_parent().move_child(header, 0)


## The manager's Refresh: rediscover the mods, and let those that only show an initials tile look for a picture again.
func refresh_all() -> void:
	if not editor.model.busy:
		icons.forget_pictureless()
	editor.model.refresh()


## Header of the Details tab: the picture (or initials tile), the name and where the picture came from.
func refresh_picture() -> void:
	var key: String = selected_key()
	(picture.get_parent() as Control).visible = not key.is_empty()
	if key.is_empty():
		return
	var shown: String = editor.model.layer_name(key)
	picture.texture = icons.large_texture(key, shown)
	picture_name.text = shown
	picture_note.text = source_words(key)
	picture_priority.text = ""


## Layers in the selected mod's chain: the mod itself plus every mod it is a patch of that is in this
## order (known chains and `parents` on the service row). One for a mod with no known parent.
func chain_layers(key: String) -> int:
	if _chains == null:
		_chains = ChainParents.shipped()
	var records: Dictionary = {}
	for record: Dictionary in editor.model.layer_rows + editor.model.records:
		records[str(record.get("key", ""))] = record
	var present: Dictionary = {}
	for layer: Dictionary in ManagerState.rows(editor.draft.get("layers")):
		present[str(layer.get("key", ""))] = true
	var count: int = 1
	for ancestor: String in _chains.ancestors_of(key, records):
		if present.has(ancestor):
			count += 1
	return count


func popup(position: Vector2) -> void:
	for index: int in 4:
		menu.set_item_disabled(index, editor._selected < 0 or (EDIT_ACTIONS.has(index) and editor.is_locked()))
	menu.set_item_disabled(2, editor.workshop_url().is_empty())
	# #68: a missing mod has no folder; the entry is off and says why (its Workshop page stays the way to get it).
	var no_folder: bool = editor._selected >= 0 and selected_root().is_empty()
	menu.set_item_disabled(1, menu.is_item_disabled(1) or no_folder)
	menu.set_item_tooltip(1, NO_FOLDER if no_folder else "")
	var row: TreeItem = editor._tree.current_row()
	var heading: bool = row != null and row.get_metadata(0) is Dictionary
	menu.set_item_text(3, "Remove separator" if heading else "Remove from profile")
	if heading:
		menu.set_item_disabled(3, editor.is_locked())
	menu.set_item_disabled(4, editor.is_locked() or not heading)
	menu.position = Vector2i(editor._tree.global_position + position)
	menu.popup()


func _context_action(id: int) -> void:
	if EDIT_ACTIONS.has(id) and editor.is_locked():
		return
	match id:
		0: editor.begin_rename()
		1:
			if not selected_key().is_empty():
				var root: String = selected_root()
				if root.is_empty():
					editor.model.show_error(NO_FOLDER + ".")
				else:
					var error: int = editor.shell_open.call(root)
					if error != OK:
						editor.model.show_error("Could not open the mod folder (%s)." % error)
		2: editor.open_workshop()
		3: editor.remove_selected()
		4:
			var row: TreeItem = editor._tree.current_row()
			if row != null and row.get_metadata(0) is Dictionary:
				var key: String = str(ManagerState.object(row.get_metadata(0)).get("separator", -1))
				collapsed[key] = collapsed.get(key, false) != true
				editor.draft["collapsed"] = collapsed.duplicate()
				if not editor.dirty and editor.list_state.write(editor.draft, ManagerListState.active_layers(editor.draft)) != OK:
					editor.model.show_error("Could not save collapsed groups.")
				editor.render()


## Where a mod comes from, for the Details header (#98: no Workshop number as the title; the Details text lists it).
static func source_words(key: String) -> String:
	if key.begins_with("workshop:"):
		return "Workshop mod"
	if key.begins_with("builtin:"):
		return "Built in"
	return "From your Mods folder" if key.begins_with("mods:") else "Local mod"


func selected_key() -> String:
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers"))
	return str(layers[editor._selected].get("key", "")) if editor._selected >= 0 and editor._selected < layers.size() else ""


## Folder of the selected layer; "" for a missing mod (or no selection).
func selected_root() -> String:
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers"))
	return str(layers[editor._selected].get("root", "")) if editor._selected >= 0 and editor._selected < layers.size() else ""


func render() -> void:
	var row: TreeItem = editor._tree.get_root().get_first_child()
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers"))
	var flags_by_key: Dictionary = {}
	for warning: Dictionary in editor.model.order_check.diagnostics + editor.model.order_check.warnings:
		var key: String = str(warning.get("key", ""))
		var flags: PackedStringArray = flags_by_key.get(key, PackedStringArray())
		flags.append(PlayerWords.scrub(str(warning.get("message", "")), editor.model))
		flags_by_key[key] = flags
	while row != null:
		if row.get_metadata(0) is int:
			var index: int = int(str(row.get_metadata(0)))
			var key: String = str(layers[index].get("key", ""))
			var status: String = str(row.get_metadata(LoadOrderTree.COL_SOURCE))
			var flags: PackedStringArray = flags_by_key.get(key, PackedStringArray())
			if not flags.is_empty():
				status += " • " + " | ".join(flags)
				if editor.model.discovery_complete and not row.get_text(LoadOrderTree.COL_NAME).ends_with(" ⚠"):
					row.set_text(LoadOrderTree.COL_NAME, row.get_text(LoadOrderTree.COL_NAME) + " ⚠")
					row.set_custom_color(LoadOrderTree.COL_NAME, Color("e8b85a"))
			var counts: String = row.get_tooltip_text(LoadOrderTree.COL_SOURCE)
			row.set_tooltip_text(LoadOrderTree.COL_NAME, row.get_text(LoadOrderTree.COL_NAME) + "\n" + status
				+ ("\n" + counts if not counts.is_empty() else ""))
			row.set_tooltip_text(LoadOrderTree.COL_SOURCE, "Profile load check: " + editor.model.load_check.status())
		row = row.get_next()
	apply_collapsed()


func apply_collapsed() -> void:
	var root: TreeItem = editor._tree.get_root()
	if root == null:
		return
	var hidden_group: bool = false
	var row: TreeItem = root.get_first_child()
	while row != null:
		var metadata: Variant = row.get_metadata(0)
		if metadata is Dictionary:
			var heading: Dictionary = metadata
			hidden_group = collapsed.get(str(heading.get("separator", -1)), false) == true
			row.visible = true
		elif metadata is int:
			row.visible = not hidden_group
		row = row.get_next()


func show_details() -> void:
	var key: String = selected_key()
	refresh_picture()
	if key.is_empty():
		technical.visible = false
		details.text = "Select a mod to view its source and parents.\nNo conflict or file results are available yet."
		return
	var info: Dictionary = editor._info(key)
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers"))
	var totals: Dictionary = editor.model.file_conflicts.layer_totals(key) if editor.model.file_conflicts != null else {}
	# v7 fixed-width block (DetailsBlock): one aligned line per fact, no blank gaps; the summary last.
	var lines: PackedStringArray = PackedStringArray([DetailsBlock.line("Priority", str(layers.size() - editor._selected)), DetailsBlock.files(totals),
		DetailsBlock.picture(icons.source_of(key), icons.dimensions_of(key), ModIconFiles.initials(editor.model.layer_name(key))),
		DetailsBlock.line("ID", key)])
	var facts: Dictionary = {"Version": ModinfoView.version(info), "Updated": info.get("updated", info.get("time_updated", ""))}
	for field: String in ["state", "why", "parents", "parent_reasons", "requirements", "warnings"]:
		facts[field.capitalize()] = info.get(field)
	var modinfo: Dictionary = ModinfoView.of(info).duplicate()
	for long: String in ["summary", "icon", "version"]:
		modinfo.erase(long)
	for field: Variant in modinfo:
		facts[str(field).capitalize()] = modinfo[field]
	for label: String in facts:
		var value: String = _readable(facts[label]).replace("\n", ", ")
		if not value.is_empty():
			lines.append(DetailsBlock.line(label, value))
	lines.append(DetailsBlock.line("Load check", editor.model.load_check.status().trim_prefix("Load check: ")))
	technical_text = "\n".join(lines)
	var description: String = str(editor.model.workshop_descriptions.get(key, ""))
	if description.is_empty():
		description = ModinfoView.local_description(str(info.get("root", "")))
	var main: PackedStringArray = []
	if not description.is_empty():
		main.append("Description\n" + description + "\n")
	main.append(DetailsBlock.line("Source", DetailsBlock.source(key, info)))
	main.append(DetailsBlock.line("Folder", DetailsBlock.short_folder(str(info.get("root", "")))))
	technical.visible = true
	technical.text = "Technical ▾" if technical.button_pressed else "Technical ▸"
	if technical.button_pressed:
		main.append("\n" + technical_text)
	details.text = "\n".join(main)


func is_locked() -> bool:
	return editor.is_locked()


func open_exchange(import_mode: bool) -> void:
	if editor.is_locked():
		return
	importing = import_mode
	exchange.title = "Import modlist.txt — paste contents, then OK" if importing else "Export modlist.txt — copy contents"
	text.editable = importing
	text.text = "" if importing else ModlistFormat.encode(ManagerState.rows(editor.draft.get("layers")), ManagerState.rows(editor.draft.get("separators")))
	exchange.popup_centered()
	text.grab_focus()
	if not importing:
		text.select_all()


func import_text(contents: String) -> void:
	if editor.is_locked():
		return
	var parsed: Dictionary = ModlistFormat.decode(contents, editor.model.records)
	var unknown: PackedStringArray = parsed["unknown"]
	if not unknown.is_empty():
		editor.model.show_error("Import not applied. Resolve these modlist.txt entries first:\n" + "\n".join(unknown))
		return
	var previous_groups: int = ManagerState.rows(editor.draft.get("separators")).size()
	var imported: Array[Dictionary] = ManagerState.rows(parsed["layers"])
	var listed: Dictionary = {}
	for entry: Dictionary in imported:
		listed[str(entry.get("key", ""))] = true
	var kept: int = 0
	for entry: Dictionary in ManagerState.rows(editor.draft.get("layers")):
		if not listed.has(str(entry.get("key", ""))):
			var disabled: Dictionary = entry.duplicate(true)
			disabled["enabled"] = false
			imported.append(disabled)
			kept += 1
	editor.draft["layers"] = imported
	editor.draft["separators"] = parsed["separators"]
	editor.draft["collapsed"] = {}
	editor.draft = ManagerListState.presentation(editor.draft)
	collapsed = ManagerState.object(editor.draft["collapsed"])
	editor._selected = -1
	editor._edit()
	var message: String = "Import applied."
	if kept > 0:
		message += " %s unlisted rows kept disabled." % kept
	if previous_groups > 0:
		message += " %s existing groups replaced with %s imported groups; collapse reset." % [previous_groups, ManagerState.rows(parsed["separators"]).size()]
	editor.model.show_error(message + " Save to apply the active order.")


func _readable(value: Variant) -> String:
	if value is Dictionary:
		var fields: Dictionary = value
		if fields.has("key"):
			var shown: String = editor.model.layer_name(str(fields["key"]))
			var reason: String = _readable(fields.get("reason", fields.get("why", "")))
			return shown + (" (" + reason + ")" if not reason.is_empty() else "")
		var lines: PackedStringArray = PackedStringArray()
		for field: Variant in fields:
			lines.append(str(field).capitalize() + ": " + _readable(fields[field]))
		return "\n".join(lines)
	if value is Array:
		var entries: Array = value
		var lines: PackedStringArray = PackedStringArray()
		for entry: Variant in entries:
			lines.append(_readable(entry))
		return "\n".join(lines)
	if value is PackedStringArray:
		var entries: PackedStringArray = value
		return ", ".join(entries)
	return "" if value == null else str(value)

class_name FirstRunPicker
extends PopupPanel
## "Add from Steam" in the first-run card: tick installed mods (Steam Workshop and the game's Mods folder), see
## them numbered in picking order, reorder or remove them, and get a yellow, non-blocking warning when a patch
## would load below its base. Cancel throws the changes away; "Add N mods" hands the keys to the card.
## Drawn as mock-up v7: a picture (or initials tile) before every name, blue-grey picked rows, an amber patch row
## and warning line, section headings with counts, and the blue "Add N mods" button. The window behind is dimmed
## by the shared DimOverlay.

signal accepted(keys: Array[String])

const HINT: String = "Load order matters: higher numbers win, so put base mods first (#1) and patches after them."
const KINDS: Dictionary = {"workshop": "Workshop", "mods-folder": "Mods folder", "manual": "Manual"}
## Mock-up v7: the patch row and the warning line share the amber fill (#5a4a1f); the number is #f0c040.
const WARNING_FILL: Color = Color("5a4a1f")
const WARNING_EDGE: Color = Color("a8861f")
const WARNING_NUMBER: Color = Color("f0c040")
## Picked rows are blue-grey (#46586d), like the selected row of the main list.
const PICK_FILL: Color = Color("46586d")
## The panel is opaque (mock-up v6 --panel #363636 with the #1c1c1c line): the card and the top bar must not show through.
const PANEL_FILL: Color = Color("363636")
const PANEL_EDGE: Color = Color("1c1c1c")
const ICON_SIDE: int = 22

var picks: FirstRunPicks = FirstRunPicks.new()
## The icon store of the main list (real pictures). Without one the initials tiles stand in.
var icons: ModIconStore = null
var _model: ManagerModel
var _rows: VBoxContainer = VBoxContainer.new()
var _warning_box: PanelContainer = PanelContainer.new()
var _warning_text: Label = Label.new()
var _fix: Button = Button.new()
var _heading: Label = Label.new()
var _available: VBoxContainer = VBoxContainer.new()
var _confirm: Button = Button.new()
var _cancel: Button = Button.new()
var _boxes: Dictionary = {}
## key -> its row in the list; a picked mod leaves the list (mock-up v7 shows it only under YOUR PICKS).
var _list_rows: Dictionary = {}
## Where the popup was asked to open (set only when anchored); kept after the engine fits the popup into the window.
var _spot: Vector2i = Vector2i.ZERO
var _anchored: bool = false
var _workshop_keys: Array[String] = []
var _folder_keys: Array[String] = []
var _tiles: ModIconTiles = ModIconTiles.new()
## key -> the TextureRects that show that mod's picture (list rows and pick rows), refreshed when a picture arrives.
var _pictures: Dictionary = {}


func _init() -> void:
	name = "FirstRunPicker"
	var panel: StyleBoxFlat = StyleBoxFlat.new()
	panel.bg_color = PANEL_FILL
	panel.border_color = PANEL_EDGE
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(6)
	panel.set_content_margin_all(14.0)
	add_theme_stylebox_override("panel", panel)
	add_child(_tiles)
	var form: VBoxContainer = VBoxContainer.new()
	form.custom_minimum_size = Vector2(560, 0)
	add_child(form)
	var picks_heading: Label = _label("YOUR PICKS · LOAD ORDER (higher # wins, lower in the list)", true)
	picks_heading.name = "PicksHeading"
	form.add_child(picks_heading)
	_rows.name = "PickRows"
	form.add_child(_rows)
	var hint: Label = _label(HINT, true)
	hint.name = "Hint"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(hint)
	_warning_box.name = "Warning"
	_warning_box.add_theme_stylebox_override("panel", _box(WARNING_FILL, WARNING_EDGE, 4, 10.0, 6.0))
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	_warning_box.add_child(line)
	var triangle: Label = Label.new()
	triangle.name = "WarningTriangle"
	triangle.text = "⚠"
	triangle.add_theme_color_override("font_color", WARNING_NUMBER)
	line.add_child(triangle)
	_warning_text.name = "WarningText"
	_warning_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warning_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_warning_text.custom_minimum_size = Vector2(380, 0)
	line.add_child(_warning_text)
	_fix.name = "FixOrder"
	_fix.text = "Fix order"
	_fix.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_fix.pressed.connect(picks.fix)
	line.add_child(_fix)
	form.add_child(_warning_box)
	_heading.name = "AvailableHeading"
	_heading.add_theme_font_size_override("font_size", 12)
	_heading.modulate = Color(1, 1, 1, 0.65)
	form.add_child(_heading)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 180)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_available.name = "Available"
	_available.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_available)
	form.add_child(scroll)
	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 8)
	_cancel.name = "PickerCancel"
	_cancel.text = "Cancel"
	_cancel.pressed.connect(hide)
	buttons.add_child(_cancel)
	_confirm.name = "PickerAdd"
	PrimaryStyle.apply(_confirm)
	_confirm.pressed.connect(func() -> void:
		accepted.emit(picks.keys_low_to_high())
		hide())
	buttons.add_child(_confirm)
	form.add_child(buttons)
	picks.changed.connect(_render)
	_tiles.tile_ready.connect(func(key: String, _side: int) -> void: _picture_ready(key))


## Opens with the card's current picks as the starting point. With `anchor` (the "Add from Steam" button) the
## popup opens right under it; without one it is centred.
func open(model: ManagerModel, current: Array[String], chains: ChainParents, anchor: Control = null) -> void:
	_model = model
	picks.chains = chains
	picks.records = {}
	for record: Dictionary in _installed():
		picks.records[str(record.get("key", ""))] = record
	picks.set_keys(current)
	if icons != null and not icons.icon_ready.is_connected(_picture_ready):
		icons.icon_ready.connect(_picture_ready)
	_build_available()
	_render()
	_anchored = anchor != null and anchor.is_inside_tree()
	if not _anchored:
		popup_centered()
	else:
		_spot = _below(anchor)
		popup(Rect2i(_spot, Vector2i.ZERO))
		_shrink.call_deferred()


## Top-left of the popup, as mock-up v7 places it: its left edge at the anchor's (the "Add from Steam" button), its
## top edge just under the top bar, so the bar stays visible. Without a top bar it sits right under the anchor.
func _below(anchor: Control) -> Vector2i:
	var rect: Rect2 = anchor.get_global_rect()
	var bar: Control = anchor.get_tree().root.find_child("TopBar", true, false) as Control
	var top: float = (bar.get_global_rect().end.y if bar != null else rect.end.y) + 4.0
	var spot: Vector2 = Vector2(rect.position.x, top)
	var window: Window = anchor.get_window()
	if window != null and not is_embedded():
		spot += Vector2(window.position)
	var room: float = float(window.size.x) if window != null else 0.0
	if room > 0.0:
		spot.x = clampf(spot.x, 0.0, maxf(0.0, room - get_contents_minimum_size().x))
	return Vector2i(spot)


func _installed() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for record: Dictionary in _model.records:
		if str(record.get("state", "installed")) == "installed" and str(record.get("kind", "")) in ["workshop", "mods-folder"] and not str(record.get("key", "")).is_empty():
			found.append(record)
	return found


func _build_available() -> void:
	for child: Node in _available.get_children():
		child.queue_free()
		_available.remove_child(child)
	_boxes.clear()
	_list_rows.clear()
	_workshop_keys.clear()
	_folder_keys.clear()
	_pictures.clear()
	var installed: Array[Dictionary] = _installed()
	for record: Dictionary in installed:
		match str(record.get("kind", "")):
			"workshop":
				_workshop_keys.append(str(record.get("key", "")))
			"mods-folder":
				_folder_keys.append(str(record.get("key", "")))
	for record: Dictionary in installed:
		var key: String = str(record.get("key", ""))
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var box: CheckBox = CheckBox.new()
		box.tooltip_text = key
		box.toggled.connect(func(_on: bool) -> void: picks.toggle(key))
		row.add_child(box)
		row.add_child(_picture(key, record))
		var title: Label = _label(_model.layer_name(key), false)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.tooltip_text = key
		title.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(title)
		row.add_child(_label(str(KINDS.get(str(record.get("kind", "")), "")), true))
		_available.add_child(row)
		_boxes[key] = box
		_list_rows[key] = row


func _render() -> void:
	for child: Node in _rows.get_children():
		child.queue_free()
		_rows.remove_child(child)
	for key: String in picks.keys_low_to_high():
		_rows.add_child(_pick_row(key))
	for key: String in _boxes:
		var box: CheckBox = _boxes[key]
		box.set_pressed_no_signal(picks.has(key))
		var list_row: Control = _list_rows[key]
		list_row.visible = not picks.has(key)
	_heading.text = "ON THIS PC · STEAM WORKSHOP (%d more) AND GAME MODS FOLDER (%d)" % [_unpicked(_workshop_keys), _unpicked(_folder_keys)]
	var problems: Array[Dictionary] = picks.warnings()
	_warning_box.visible = not problems.is_empty()
	if not problems.is_empty():
		_warning_text.text = "%s would load before its base %s, so the base overrides the patch." % [
			_model.layer_name(str(problems[0]["patch"])), _model.layer_name(str(problems[0]["base"]))]
	_confirm.text = "Add %d mod%s" % [picks.size(), "" if picks.size() == 1 else "s"]
	_confirm.disabled = picks.size() == 0
	_hug_content()


func _unpicked(keys: Array[String]) -> int:
	var left: int = 0
	for key: String in keys:
		left += 0 if picks.has(key) else 1
	return left


## The panel is as tall as its content (the picks, the warning when there is one, the list): shrink it when the
## warning row goes away. The minimum size is only known after the layout pass, so shrink again after it.
func _hug_content() -> void:
	reset_size()
	_shrink.call_deferred()


func _shrink() -> void:
	if is_inside_tree():
		size = Vector2i(size.x, 0)
		if _anchored:
			position = _spot


func _pick_row(key: String) -> PanelContainer:
	var patch_below: bool = false
	for problem: Dictionary in picks.warnings():
		patch_below = patch_below or str(problem["patch"]) == key
	var frame: PanelContainer = PanelContainer.new()
	frame.name = "Pick" + str(picks.number(key))
	frame.add_theme_stylebox_override("panel", _box(WARNING_FILL if patch_below else PICK_FILL, Color(0, 0, 0, 0), 0, 10.0, 4.0))
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	frame.add_child(row)
	var number: Label = _label(str(picks.number(key)), false)
	number.custom_minimum_size = Vector2(24, 0)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	number.add_theme_color_override("font_color", WARNING_NUMBER if patch_below else Color.WHITE)
	row.add_child(number)
	var record: Dictionary = picks.records.get(key, {})
	row.add_child(_picture(key, record))
	var title: Label = _label(_model.layer_name(key), false)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.tooltip_text = key
	title.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(title)
	var up: Button = _tool("↑", "Load earlier (lower number)", picks.can_move_down(key), func() -> void: picks.move_down(key))
	up.name = "Up"
	var down: Button = _tool("↓", "Load later (higher number)", picks.can_move_up(key), func() -> void: picks.move_up(key))
	down.name = "Down"
	var remove: Button = _tool("✕", "Remove from the picks", true, func() -> void: picks.remove(key))
	remove.name = "Remove"
	row.add_child(up)
	row.add_child(down)
	row.add_child(remove)
	return frame


## The mod's picture, ICON_SIDE px: its own icon when the store has one, else the initials tile.
func _picture(key: String, record: Dictionary) -> TextureRect:
	var rect: TextureRect = TextureRect.new()
	rect.name = "Picture"
	rect.custom_minimum_size = Vector2(ICON_SIDE, ICON_SIDE)
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if icons != null:
		var info: Dictionary = {"modinfo": record.get("modinfo")}
		icons.request(key, str(record.get("root", "")), OrderListRows.icon_name(info))
	rect.texture = _texture(key)
	if not _pictures.has(key):
		_pictures[key] = []
	var holders: Array = _pictures[key]
	holders.append(rect)
	return rect


func _texture(key: String) -> Texture2D:
	var title: String = _model.layer_name(key)
	if icons != null:
		return icons.small_texture(key, title)
	return _tiles.texture(key, title, ModIconStore.SMALL)


func _picture_ready(key: String) -> void:
	var holders: Array = _pictures.get(key, [])
	for holder: Variant in holders:
		if holder is TextureRect and is_instance_valid(holder):
			var rect: TextureRect = holder
			rect.texture = _texture(key)


func _tool(text: String, tip: String, enabled: bool, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.tooltip_text = tip
	button.disabled = not enabled
	button.custom_minimum_size = Vector2(32, 0)
	button.pressed.connect(action)
	return button


func _box(fill: Color, edge: Color, radius: int, margin_x: float, margin_y: float) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(1 if edge.a > 0.0 else 0)
	box.set_corner_radius_all(radius)
	box.content_margin_left = margin_x
	box.content_margin_right = margin_x
	box.content_margin_top = margin_y
	box.content_margin_bottom = margin_y
	return box


func _label(text: String, dim: bool) -> Label:
	var label: Label = Label.new()
	label.text = text
	if dim:
		label.add_theme_font_size_override("font_size", 12)
		label.modulate = Color(1, 1, 1, 0.65)
	return label


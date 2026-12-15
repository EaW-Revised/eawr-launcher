class_name LoadOrderTree
extends Tree
## Mods and separator headings take part in drag and keyboard/controller moves; the fixed base rows only mark the top.

## `moved` is {"source": layer index} or {"separator": id}; `anchor` is the metadata of the row the line is drawn at.
signal drop_requested(moved: Dictionary, anchor: Variant, below: bool)
signal step_requested(direction: int)
## Delete: take the selected mod (or separator) out of the load order.
signal remove_requested()

## Columns: # | enabled | icon | name | overwritten files | source. Only the name cell takes the selection highlight, so the icon
## (its own column) stays on the normal row background; clicks on the other cells select the name cell.
const COL_ICON: int = 2
const COL_NAME: int = 3
const COL_COUNTS: int = 4
const COL_SOURCE: int = 5
const CLICK_COLUMNS: Array[int] = [0, COL_ICON, COL_COUNTS, COL_SOURCE]
const TITLES: Array[String] = ["#", "", "", "Mod", "", "Source"]
const COUNTS_TITLE: String = "Overwritten files"
const COUNTS_WIDTH: int = 150
## Wide enough for "Mods folder" (the patch mod's source).
const SOURCE_WIDTH: int = 112
## The saved column widths are keyed by name, so the two untitled columns need distinct ones.
const SAVED_NAMES: PackedStringArray = ["#", "On", "Icon", "Mod", "Overwritten", "Source"]

var locked: bool = false
var counts_shown: bool = false
## Rows of which nothing is read any more: struck through.
var struck: Array[TreeItem] = []
## Asked for every hovered place: (moved, anchor, below) -> bool.
var drop_check: Callable = Callable()


func restore_scroll(position: Vector2) -> void:
	for child: Node in get_children(true):
		if child is HScrollBar:
			(child as HScrollBar).value = position.x
		elif child is VScrollBar:
			(child as VScrollBar).value = position.y


func _ready() -> void:
	columns = TITLES.size()
	for column: int in columns:
		set_column_title(column, TITLES[column])
	gui_input.connect(_click_selects_name)
	resized.connect(_refit_patch_rows, CONNECT_DEFERRED)
	show_counts(false)


## A width change can wrap the patch rows' second line differently: their height is fitted again.
func _refit_patch_rows() -> void:
	PatchRowLine.fit_all(self)


## The "Overwritten files" column takes room only in Advanced mode with a file index.
func show_counts(on: bool) -> void:
	counts_shown = on
	set_column_title(COL_COUNTS, COUNTS_TITLE if on else "")
	set_column_expand(COL_COUNTS, false)
	set_column_custom_minimum_width(COL_COUNTS, COUNTS_WIDTH if on else 0)


func _draw() -> void:
	for row: TreeItem in struck:
		if not is_instance_valid(row) or not row.is_visible_in_tree():
			continue
		if row.get_text(COL_NAME).is_empty():
			continue # a patch row strikes its own name when it draws it
		var area: Rect2 = get_item_area_rect(row, COL_NAME)
		var length: float = minf(area.size.x, get_theme_font("font").get_string_size(row.get_text(COL_NAME), HORIZONTAL_ALIGNMENT_LEFT, -1, get_theme_font_size("font_size")).x)
		draw_line(Vector2(area.position.x, area.get_center().y), Vector2(area.position.x + length, area.get_center().y), Color(1, 1, 1, 0.8), 1.5)


## A row's cells other than the name (and the checkbox) never highlight; a separator heading re-enables its column 0.
static func keep_highlight_on_name(row: TreeItem) -> void:
	for column: int in CLICK_COLUMNS:
		row.set_selectable(column, false)


## The column a click on a row's cell acts on: the name cell for the #, icon and source cells, else the clicked one.
static func click_column(column: int) -> int:
	return COL_NAME if CLICK_COLUMNS.has(column) else column


## A press on a row's #, icon or source cell selects the name cell. The event itself is left alone (other
## listeners and the Tree's own handling, e.g. the right-click menu position, see it unchanged).
func _click_selects_name(event: InputEvent) -> void:
	if not event is InputEventMouseButton:
		return
	var click: InputEventMouseButton = event
	if not click.pressed or (click.button_index != MOUSE_BUTTON_LEFT and click.button_index != MOUSE_BUTTON_RIGHT):
		return
	var row: TreeItem = get_item_at_position(click.position)
	if row == null or row.get_metadata(0) is Dictionary:
		return
	var column: int = get_column_at_position(click.position)
	if click_column(column) != column:
		select_name(row, click.ctrl_pressed or click.meta_pressed)


## Selects the row through its name cell; with `extend`, toggles it in the current selection instead.
func select_name(row: TreeItem, extend: bool) -> void:
	if extend and row.is_selected(COL_NAME):
		row.deselect(COL_NAME)
		return
	if not extend:
		deselect_all()
	row.select(COL_NAME)


func _gui_input(event: InputEvent) -> void:
	if locked:
		return
	var direction: int = 0
	if event is InputEventKey:
		var key: InputEventKey = event
		if key.pressed and key.alt_pressed:
			if key.keycode == KEY_UP:
				direction = -1
			elif key.keycode == KEY_DOWN:
				direction = 1
		elif key.pressed and not key.echo and key.keycode == KEY_DELETE:
			remove_requested.emit()
			accept_event()
			return
	elif event is InputEventJoypadButton:
		var button: InputEventJoypadButton = event
		if button.pressed:
			if button.button_index == JOY_BUTTON_LEFT_SHOULDER:
				direction = -1
			elif button.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				direction = 1
	if direction != 0:
		step_requested.emit(direction)
		accept_event()


func _get_drag_data(position: Vector2) -> Variant:
	var row: TreeItem = get_item_at_position(position)
	if locked or row == null or _fixed(row) or ManagerState.object(row.get_metadata(0)).get("loose", false) == true:
		return null
	var preview: Label = Label.new()
	set_drag_preview(preview)
	var data: Dictionary = {"tree": get_instance_id()}
	if row.get_metadata(0) is int:
		preview.text = row.get_text(COL_NAME)
		data["source"] = row.get_metadata(0)
	else:
		preview.text = row.get_text(0)
		data["separator"] = ManagerState.object(row.get_metadata(0)).get("separator")
	return data


func _can_drop_data(position: Vector2, data: Variant) -> bool:
	if locked or not data is Dictionary or ManagerState.object(data).get("tree") != get_instance_id():
		return false
	drop_mode_flags = Tree.DROP_MODE_INBETWEEN
	var row: TreeItem = get_item_at_position(position)
	if row == null:
		return false
	var below: bool = get_drop_section_at_position(position) > 0
	# A fixed row takes a drop only on the lower edge of the last one: that is the top of the mods.
	if _fixed(row) and (not below or (row.get_next() != null and _fixed(row.get_next()))):
		return false
	return not drop_check.is_valid() or drop_check.call(ManagerState.object(data), row.get_metadata(0), below) == true


func _drop_data(position: Vector2, data: Variant) -> void:
	if not _can_drop_data(position, data):
		return
	var row: TreeItem = get_item_at_position(position)
	drop_requested.emit(ManagerState.object(data), row.get_metadata(0), get_drop_section_at_position(position) > 0)


static func _fixed(row: TreeItem) -> bool:
	return not (row.get_metadata(0) is int or row.get_metadata(0) is Dictionary)


func current_row() -> TreeItem:
	var row: TreeItem = get_selected()
	if row != null:
		for column: int in columns:
			if row.is_selected(column):
				return row
	return get_next_selected(null)

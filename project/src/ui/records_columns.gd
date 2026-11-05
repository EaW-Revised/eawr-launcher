class_name RecordsColumns
extends RefCounted
## Fits a bounded sample; widths explicitly dragged by the user take precedence.

const MAX_WIDTH: int = 360
const MIN_WIDTH: int = 48
const SAMPLE_ROWS: int = 200
const PADDING: int = 28

var tree: Tree
var settings: LayerNames
var key: String
var titles: PackedStringArray
var manual: Dictionary = {}
var dragging: int = -1
var drag_start: float = 0.0
var width_start: int = 0


static func attach(target: Tree, store: LayerNames, id: String) -> RecordsColumns:
	var result: RecordsColumns = RecordsColumns.new()
	result.tree = target
	result.settings = store
	result.key = "records-column-widths:" + id
	var saved: Variant = store.ui_value(result.key) if store != null else null
	if saved is Dictionary:
		result.manual = saved
	target.gui_input.connect(result._input)
	return result


func fit(column_titles: PackedStringArray) -> void:
	titles = column_titles
	var font: Font = tree.get_theme_font("font")
	var font_size: int = tree.get_theme_font_size("font_size")
	var widths: PackedInt32Array = PackedInt32Array()
	for title: String in titles:
		widths.append(clampi(int(ceilf(font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)) + PADDING, MIN_WIDTH, MAX_WIDTH))
	var root: TreeItem = tree.get_root()
	var pending: Array[TreeItem] = []
	if root != null:
		var child: TreeItem = root.get_first_child()
		while child != null and pending.size() < SAMPLE_ROWS:
			pending.append(child)
			child = child.get_next()
	var index: int = 0
	while index < pending.size() and index < SAMPLE_ROWS:
		var item: TreeItem = pending[index]
		for column: int in titles.size():
			var text: String = item.get_text(column).left(512)
			for line: String in text.split("\n"):
				widths[column] = mini(MAX_WIDTH, maxi(widths[column], int(ceilf(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)) + PADDING))
		var child: TreeItem = item.get_first_child()
		while child != null and pending.size() < SAMPLE_ROWS:
			pending.append(child)
			child = child.get_next()
		index += 1
	for column: int in titles.size():
		var saved: Variant = manual.get(titles[column])
		if saved is int or saved is float:
			widths[column] = clampi(int(str(saved)), MIN_WIDTH, 4000)
		tree.set_column_expand(column, false)
		tree.set_column_clip_content(column, true)
		tree.set_column_custom_minimum_width(column, widths[column])


func _input(event: InputEvent) -> void:
	var button: InputEventMouseButton = event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			if button.position.y > tree.get_theme_font_size("title_button_font_size") + 16:
				return
			var edge: float = 0.0
			for node: Node in tree.get_children(true):
				if node is HScrollBar:
					edge = -(node as HScrollBar).value
			for column: int in titles.size():
				edge += tree.get_column_width(column)
				if absf(button.position.x - edge) <= 5.0:
					dragging = column
					drag_start = button.position.x
					width_start = tree.get_column_width(column)
					tree.accept_event()
					break
		elif dragging >= 0:
			manual[titles[dragging]] = tree.get_column_width(dragging)
			if settings != null:
				settings.set_ui_value(key, manual)
			dragging = -1
			tree.accept_event()
	var motion: InputEventMouseMotion = event as InputEventMouseMotion
	if motion != null and dragging >= 0:
		tree.set_column_custom_minimum_width(dragging, clampi(width_start + int(motion.position.x - drag_start), MIN_WIDTH, 4000))
		tree.accept_event()

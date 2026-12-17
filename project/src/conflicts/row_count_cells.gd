class_name RowCountCells
extends RefCounted
## Writes the added and removed lines beside the files of the tree, and asks for those of the rows on screen. The
## tree draws again when it scrolls, opens a folder or changes size, so that is when the rows are looked at.

const COLUMN: int = 1
const NARROWEST: int = 96
const WIDEST: int = 220
const ADDED: Color = Color("8fd18f")
const REMOVED: Color = Color("e58b8b")

var view: ConflictFilesView
var counts: RowCounts
## () -> the profile id
var profile: Callable
var _queued: bool = false


func _init(files: ConflictFilesView, rows: RowCounts, profile_id: Callable) -> void:
	view = files
	counts = rows
	profile = profile_id
	view.tree.draw.connect(queue)
	counts.counted.connect(queue)


func queue() -> void:
	if not _queued:
		_queued = true
		_look.call_deferred()


func rows_on_screen() -> Array[TreeItem]:
	var tree: Tree = view.tree
	var result: Array[TreeItem] = []
	var item: TreeItem = null
	var y: float = 2.0
	while item == null and y < minf(tree.size.y, 80.0):
		item = tree.get_item_at_position(Vector2(8.0, y))
		y += 6.0
	if item == null:
		return result
	var most: int = ceili(tree.size.y / maxf(tree.get_item_area_rect(item).size.y, 16.0)) + 1
	while item != null and result.size() < most:
		result.append(item)
		item = item.get_next_visible()
	return result


func _look() -> void:
	_queued = false
	if not view.is_visible_in_tree() or view.layer.is_empty():
		return
	var missing: PackedStringArray = PackedStringArray()
	for item: TreeItem in rows_on_screen():
		var meta: Dictionary = ManagerState.object(item.get_metadata(0))
		var entry: Dictionary = ManagerState.object(meta.get("entry"))
		# A file only one mod has compares with nothing.
		if entry.is_empty() or str(meta.get("section", "")) == "only":
			continue
		var path: String = str(entry.get("path", ""))
		var result: Dictionary = counts.of(view.layer, path)
		if result.is_empty():
			missing.append(path)
		else:
			_show(item, result)
	var id: String = profile.call()
	counts.want(id, view.layer, missing)


func _show(item: TreeItem, result: Dictionary) -> void:
	var plus: String = ""
	var minus: String = ""
	var text: String = str(result.get("text", ""))
	if result.has("plus"):
		plus = "+" + CopyCompare.lines(int(str(result["plus"])))
		minus = "-" + CopyCompare.lines(int(str(result["minus"])))
		text = "%s / %s" % [plus, minus]
	if text.is_empty() or item.get_text(COLUMN) == text:
		return
	item.set_text(COLUMN, text)
	item.set_tooltip_text(COLUMN, text)
	if not plus.is_empty():
		# The tree has one colour per cell: its own text is hidden and the two halves are drawn over it.
		item.set_cell_mode(COLUMN, TreeItem.CELL_MODE_CUSTOM)
		item.set_custom_color(COLUMN, Color(0, 0, 0, 0))
		item.set_custom_draw_callback(COLUMN, _draw_counts.bind(plus, minus))
	_widen(text)


func _widen(text: String) -> void:
	var font: Font = view.tree.get_theme_font("font")
	var wanted: int = mini(ceili(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		view.tree.get_theme_font_size("font_size")).x) + 16, WIDEST)
	if wanted > view.tree.get_column_width(COLUMN):
		view.tree.set_column_custom_minimum_width(COLUMN, maxi(wanted, NARROWEST))


func _draw_counts(_item: TreeItem, rect: Rect2, plus: String, minus: String) -> void:
	var tree: Tree = view.tree
	var font: Font = tree.get_theme_font("font")
	var size: int = tree.get_theme_font_size("font_size")
	var y: float = rect.position.y + (rect.size.y - font.get_height(size)) / 2.0 + font.get_ascent(size)
	var x: float = rect.position.x + 4.0
	var parts: Array = [[plus, ADDED], [" / ", tree.get_theme_color("font_color")], [minus, REMOVED]]
	for part: Array in parts:
		var text: String = part[0]
		var color: Color = part[1]
		var room: float = rect.end.x - x
		if room <= 0.0:
			return
		tree.draw_string(font, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, room, size, color)
		x += font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x

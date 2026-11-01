class_name ColumnMemory
extends RefCounted
## Remembers the widths a player gave a Tree's columns. One column (the "flex" column) takes the free space;
## every other column keeps a fixed width that the player can drag and that survives a restart.

var tree: Tree
var settings: LayerNames
var key: String
var flex: int
var _titles: PackedStringArray = PackedStringArray()
var _widths: Dictionary = {}


## titles identify the columns in the saved data, so a table whose columns change keeps what still matches.
static func attach(target: Tree, store: LayerNames, id: String, titles: PackedStringArray, flex_column: int,
		defaults: PackedInt32Array) -> ColumnMemory:
	var memory: ColumnMemory = ColumnMemory.new()
	memory.tree = target
	memory.settings = store
	memory.key = "columns:" + id
	memory.flex = flex_column
	memory.configure(titles, defaults)
	target.gui_input.connect(memory._tree_input)
	return memory


## Applies the remembered (or default) widths; call again after the columns changed.
func configure(titles: PackedStringArray, defaults: PackedInt32Array) -> void:
	_titles = titles
	var saved: Dictionary = {}
	var stored: Variant = settings.ui_value(key) if settings != null else null
	if stored is Dictionary:
		saved = stored
	_widths = {}
	for column: int in titles.size():
		var width: int = defaults[column] if column < defaults.size() else 80
		var remembered: Variant = saved.get(titles[column])
		if remembered is float or remembered is int:
			width = clampi(int(str(remembered)), 24, 4000)
		_widths[titles[column]] = width
		tree.set_column_clip_content(column, true)
		tree.set_column_expand(column, column == flex)
		tree.set_column_custom_minimum_width(column, width)


## The widths as shown now, by column title.
func current_widths() -> Dictionary:
	var result: Dictionary = {}
	for column: int in _titles.size():
		result[_titles[column]] = tree.get_column_width(column)
	return result


## Stores the widths the player dragged to; the flex column keeps only a minimum.
func save() -> bool:
	if settings == null:
		return false
	var shown: Dictionary = current_widths()
	var stored: Dictionary = {}
	for column: int in _titles.size():
		var title: String = _titles[column]
		stored[title] = int(str(_widths[title])) if column == flex else int(str(shown[title]))
	var changed: bool = false
	for title: String in stored:
		if int(str(stored[title])) != int(str(_widths.get(title, 0))):
			changed = true
	if not changed:
		return true
	_widths = stored
	return settings.set_ui_value(key, stored)


func _tree_input(event: InputEvent) -> void:
	var button: InputEventMouseButton = event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT and not button.pressed:
		save()

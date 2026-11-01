class_name TreeCopy
extends PopupMenu
## Right-click "Copy cell" / "Copy row" and Ctrl+C (row) for a read-only Tree. Presentation only.

const COPY_CELL: int = 0
const COPY_ROW: int = 1

var tree: Tree
var _item: TreeItem
var _column: int = 0


static func attach(target: Tree) -> TreeCopy:
	var menu: TreeCopy = TreeCopy.new()
	menu.tree = target
	menu.add_item("Copy cell", COPY_CELL)
	menu.add_item("Copy row", COPY_ROW)
	menu.id_pressed.connect(menu._chosen)
	target.add_child(menu)
	target.allow_rmb_select = true
	target.gui_input.connect(menu._tree_input)
	return menu


static func row_text(target: Tree, item: TreeItem) -> String:
	var cells: PackedStringArray = PackedStringArray()
	for column: int in target.columns:
		cells.append(item.get_text(column))
	return "\t".join(cells)


func _tree_input(event: InputEvent) -> void:
	var button: InputEventMouseButton = event as InputEventMouseButton
	if button != null and button.pressed and button.button_index == MOUSE_BUTTON_RIGHT:
		_item = tree.get_item_at_position(button.position)
		_column = tree.get_column_at_position(button.position)
		if _item != null:
			_item.select(maxi(_column, 0))
			popup(Rect2i(Vector2i(tree.get_screen_position() + button.position), Vector2i.ZERO))
		tree.accept_event()
		return
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_C and key.is_command_or_control_pressed():
		var selected: TreeItem = tree.get_selected()
		if selected != null:
			DisplayServer.clipboard_set(row_text(tree, selected))
			tree.accept_event()


func _chosen(id: int) -> void:
	if _item == null:
		return
	DisplayServer.clipboard_set(row_text(tree, _item) if id == COPY_ROW else _item.get_text(maxi(_column, 0)))

class_name LoadOrderTree
extends Tree
## Only editable profile rows participate in drag and keyboard/controller moves.

signal move_requested(source: int, destination: int)
signal step_requested(direction: int)

var locked: bool = false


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
	if locked or row == null or not row.get_metadata(0) is int:
		return null
	var preview: Label = Label.new()
	preview.text = row.get_text(2)
	set_drag_preview(preview)
	drop_mode_flags = Tree.DROP_MODE_INBETWEEN
	return {"tree": get_instance_id(), "source": row.get_metadata(0)}


func _can_drop_data(position: Vector2, data: Variant) -> bool:
	var row: TreeItem = get_item_at_position(position)
	if locked or not data is Dictionary or row == null:
		return false
	var payload: Dictionary = data
	return payload.get("tree") == get_instance_id() and row.get_metadata(0) is int


func _drop_data(position: Vector2, data: Variant) -> void:
	if not _can_drop_data(position, data):
		return
	var payload: Dictionary = data
	var row: TreeItem = get_item_at_position(position)
	var source: int = int(str(payload["source"]))
	var target: int = int(str(row.get_metadata(0)))
	move_requested.emit(source, drop_index(source, target, get_drop_section_at_position(position) > 0))


static func drop_index(source: int, target: int, below: bool) -> int:
	var destination: int = target + (1 if below else 0)
	return destination - 1 if source < destination else destination


func current_row() -> TreeItem:
	var row: TreeItem = get_selected()
	if row != null and row.is_selected(0):
		return row
	return get_next_selected(null)

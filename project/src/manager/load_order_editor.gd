class_name LoadOrderEditor
extends VBoxContainer
## Edits explicit profile arrays only; checks and all dependency warnings come from the service.

signal draft_changed()

var model: ManagerModel
var draft: Dictionary = {}
var dirty: bool = false
var shell_open: Callable = OS.shell_open
var _profile: Dictionary = {}
var _selected: int = -1
var _selected_separator: int = -1
var _rendering: bool = false
var _selected_keys: PackedStringArray = PackedStringArray()
var extras: OrderListTools
var list_state: ManagerListState = ManagerListState.new()
var _pending_save: Dictionary = {}
var _available: Array[Dictionary] = []

@onready var _tree: LoadOrderTree = %Layers
@onready var _add: OptionButton = %AddLayerChoice
@onready var _label: LineEdit = %SeparatorLabel
@onready var _note: Label = %OrderNote
@onready var _name_dialog: ConfirmationDialog = %LayerNameDialog
@onready var _name_input: LineEdit = %LayerNameInput


func bind(state: ManagerModel) -> void:
	model = state
	model.client.response_received.connect(saved_response)
	extras = OrderListTools.new(self)
	_tree.columns = 6
	var titles: Array[String] = ["#", "On", "Name", "Flags / state", "Version", "Updated"]
	var widths: PackedInt32Array = PackedInt32Array([48, 36, 150, 120, 60, 60])
	for column: int in 6:
		_tree.set_column_title(column, titles[column])
		_tree.set_column_expand(column, column == 2 or column == 3)
		_tree.set_column_custom_minimum_width(column, widths[column])
	_tree.item_edited.connect(_toggle_enabled)
	_tree.item_selected.connect(_selection_changed)
	_tree.multi_selected.connect(func(_item: TreeItem, _column: int, _selected_now: bool) -> void: _selection_changed())
	_tree.move_requested.connect(move_layer)
	_tree.step_requested.connect(step)
	_button("MoveUp").pressed.connect(func() -> void: step(-1))
	_button("MoveDown").pressed.connect(func() -> void: step(1))
	_button("RemoveLayer").pressed.connect(remove_selected)
	_button("AddLayer").pressed.connect(func() -> void:
		if _add.selected >= 0 and _add.selected < _available.size():
			add_layer(_available[_add.selected]))
	_button("AddSeparator").pressed.connect(add_separator)
	_button("RemoveSeparator").pressed.connect(remove_separator)
	_button("SaveOrder").pressed.connect(func() -> void: save_order())
	_button("RevertOrder").pressed.connect(revert_order)
	_button("AcceptOrderWarnings").pressed.connect(model.accept_order_warnings)
	_button("RenameLayer").pressed.connect(begin_rename)
	_button("ResetLayerName").pressed.connect(reset_name)
	_name_dialog.confirmed.connect(confirm_rename)
	_name_dialog.register_text_enter(_name_input)
	_button("OpenWorkshop").pressed.connect(func() -> void: open_workshop())
	render()


func render() -> void:
	if model == null:
		return
	if _profile != model.selected:
		_profile = model.selected.duplicate(true)
		draft = list_state.read(_profile)
		extras.collapsed = ManagerState.object(draft.get("collapsed"))
		dirty = false
		_selected = -1
		_selected_separator = -1
		_selected_keys.clear()
	_rendering = true
	_tree.locked = model.busy or draft.is_empty()
	_tree.clear()
	var root: TreeItem = _tree.create_item()
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	var separators: Array[Dictionary] = ManagerModel.rows(draft.get("separators"))
	for index: int in layers.size() + 1:
		for separator: Dictionary in separators:
			if int(str(separator.get("before", -1))) == index:
				var heading: TreeItem = _row(root, "--- " + str(separator.get("label", "")), "separator", "display only")
				var collapsed: bool = extras.collapsed.get(str(separators.find(separator)), false) == true
				heading.set_text(0, ("> " if collapsed else "v ") + str(separator.get("label", "")))
				heading.set_tooltip_text(0, "Enter or double-click to collapse / expand this group.")
				heading.set_text(2, "")
				heading.set_text(3, "")
				heading.set_metadata(0, {"separator": separators.find(separator)})
				heading.set_expand_right(0, true)
				if separators.find(separator) == _selected_separator:
					heading.select(0)
		if index == layers.size():
			break
		var key: String = str(layers[index].get("key", ""))
		var info: Dictionary = _info(key)
		var row: TreeItem = _row(root, "", "", "")
		row.set_text(0, str(layers.size() - index))
		row.set_cell_mode(1, TreeItem.CELL_MODE_CHECK)
		var editable: bool = not _tree.locked and layers[index].get("unmanaged", false) != true
		var enabled: bool = layers[index].get("enabled", true) == true
		row.set_editable(1, editable)
		row.set_checked(1, enabled)
		row.set_text(2, model.layer_name(key))
		row.set_text(3, str(info.get("state", "unknown")) + (" • unmanaged" if layers[index].get("unmanaged", false) == true else ""))
		row.set_text(4, str(info.get("version", "")))
		row.set_text(5, str(info.get("updated", info.get("time_updated", ""))))
		row.set_metadata(0, index)
		if _selected_keys.has(key) or (_selected_keys.is_empty() and index == _selected):
			row.select(0)
	_row(root, "Forces of Corruption", "always last (fixed)", "base game")
	_row(root, "Empire at War", "always last (fixed)", "base game")
	_add.clear()
	_available.clear()
	for record: Dictionary in model.records:
		var present: bool = false
		for layer: Dictionary in layers:
			present = present or layer.get("key") == record.get("key")
		if not present:
			_available.append(record)
			_add.add_item(model.layer_name(str(record.get("key", ""))))
	_note.text = "Unsaved load order" if dirty else "Drag layers, Alt+Up/Down, or controller shoulders to reorder."
	if not dirty and str(draft.get("order_source")) == "player" and not model.client.has_capability("chain.check"):
		_note.text = "Order not checked by this EAWR version."
	for node_name: String in ["AddLayer", "AddSeparator", "RemoveSeparator", "SaveOrder", "RevertOrder", "AddMenu"]:
		_button(node_name).disabled = _tree.locked
	_button("AddLayer").disabled = _tree.locked or _available.is_empty()
	_button("SaveOrder").disabled = _tree.locked or not dirty
	_button("RevertOrder").disabled = _tree.locked or not dirty
	_add.disabled = _tree.locked
	_label.editable = not _tree.locked
	_button("AcceptOrderWarnings").visible = model.order_check.can_accept()
	_button("AcceptOrderWarnings").disabled = model.busy
	extras.render()
	_rendering = false
	_selection_changed()


func move_layer(source: int, destination: int) -> void:
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	if _tree.locked or source < 0 or source >= layers.size() or destination < 0 or destination >= layers.size() or source == destination:
		return
	if selected_indices().size() > 1:
		move_selected(destination + (1 if source < destination else 0))
		return
	_selected_keys.clear()
	var layer: Dictionary = layers[source]
	layers.remove_at(source)
	layers.insert(destination, layer)
	draft["layers"] = layers
	_selected = destination
	_edit()


func step(direction: int) -> void:
	var indices: PackedInt32Array = selected_indices()
	if indices.size() <= 1:
		move_layer(_selected, _selected + direction)
		return
	var boundary: int = indices[0] - 1 if direction < 0 else indices[-1] + 2
	if boundary < 0 or boundary > ManagerModel.rows(draft.get("layers")).size():
		return
	move_selected(boundary)


func add_layer(record: Dictionary) -> void:
	if _tree.locked:
		return
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	for layer: Dictionary in layers:
		if layer.get("key") == record.get("key"):
			return
	layers.append({"key": str(record.get("key", "")), "root": str(record.get("root", ""))})
	draft["layers"] = layers
	_selected_keys.clear()
	_selected = layers.size() - 1
	_edit()


func remove_selected() -> void:
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	if _tree.locked or _selected < 0 or _selected >= layers.size():
		return
	layers.remove_at(_selected)
	draft["layers"] = layers
	for separator: Dictionary in ManagerModel.rows(draft.get("separators")):
		if int(str(separator.get("before", 0))) > _selected:
			separator["before"] = int(str(separator["before"])) - 1
	_selected = mini(_selected, layers.size() - 1)
	_edit()


func add_separator() -> void:
	if _tree.locked or _label.text.strip_edges().is_empty():
		return
	var separators: Array[Dictionary] = ManagerModel.rows(draft.get("separators"))
	separators.append({"before": maxi(0, _selected), "label": _label.text.strip_edges()})
	draft["separators"] = separators
	_edit()


func remove_separator() -> void:
	var row: TreeItem = _tree.current_row()
	if _tree.locked or row == null or not row.get_metadata(0) is Dictionary:
		return
	var metadata: Dictionary = row.get_metadata(0)
	var separators: Array[Dictionary] = ManagerModel.rows(draft.get("separators"))
	separators.remove_at(int(str(metadata["separator"])))
	draft["separators"] = separators
	_edit()


func _edit() -> void:
	draft["order_source"] = "player"
	# Acceptance is tied to the exact submitted order, never to an edited draft.
	model.order_check.reset()
	dirty = true
	render()
	draft_changed.emit()


func _selection_changed() -> void:
	if _rendering:
		return
	_selected_keys.clear()
	var layers: Array[Dictionary] = ManagerState.rows(draft.get("layers"))
	for index: int in selected_indices():
		if index < layers.size():
			_selected_keys.append(str(layers[index].get("key", "")))
	var row: TreeItem = _tree.current_row()
	_selected = -1
	_selected_separator = int(str(ManagerState.object(row.get_metadata(0)).get("separator", -1))) if row != null else -1
	if row != null and row.get_metadata(0) is int:
		_selected = int(str(row.get_metadata(0)))
	_button("MoveUp").disabled = _tree.locked or _selected <= 0
	_button("MoveDown").disabled = _tree.locked or _selected < 0 or _selected >= ManagerModel.rows(draft.get("layers")).size() - 1
	_button("RemoveLayer").disabled = _tree.locked or _selected < 0
	_button("RemoveSeparator").disabled = _tree.locked or row == null or not row.get_metadata(0) is Dictionary
	_button("OpenWorkshop").disabled = workshop_url().is_empty()
	if extras != null:
		extras.show_details()
	var key: String = selected_key()
	_button("RenameLayer").disabled = key.is_empty()
	_button("ResetLayerName").disabled = key.is_empty() or not model.names.has_rename(key)


func selected_key() -> String:
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	if _selected < 0 or _selected >= layers.size():
		return ""
	return str(layers[_selected].get("key", ""))


func begin_rename() -> void:
	var key: String = selected_key()
	if key.is_empty():
		return
	_name_input.text = model.names.rename_of(key)
	_name_input.placeholder_text = model.layer_name(key)
	_name_dialog.popup_centered()
	_name_input.grab_focus()
	_name_input.select_all()


func confirm_rename() -> void:
	var key: String = selected_key()
	if not key.is_empty():
		model.rename_layer(key, _name_input.text)


func reset_name() -> void:
	var key: String = selected_key()
	if not key.is_empty():
		model.reset_layer_name(key)


func workshop_url() -> String:
	var row: TreeItem = _tree.current_row()
	if row == null or not row.get_metadata(0) is int:
		return ""
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	var key: String = str(layers[int(str(row.get_metadata(0)))].get("key", ""))
	var id: String = LayerNames.workshop_id(key)
	return "steam://url/CommunityFilePage/" + id if not id.is_empty() else ""



func open_workshop() -> void:
	var url: String = workshop_url()
	if not url.is_empty():
		var error: int = shell_open.call(url)
		if error != OK:
			model.show_error("Steam could not open the Workshop page (%s)." % error)


func _info(key: String) -> Dictionary:
	var merged: Dictionary = {}
	for info: Dictionary in model.records + model.layer_rows:
		if str(info.get("key", "")) == key:
			merged.merge(info, true)
	return merged



func _row(root: TreeItem, text: String, why: String, state: String) -> TreeItem:
	var row: TreeItem = _tree.create_item(root)
	row.set_text(2, text)
	row.set_text(3, why + " " + state)
	return row


func _button(node_name: String) -> Button:
	return get_node("%" + node_name) as Button


func revert_order() -> void:
	_selected_keys.clear()
	draft = list_state.read(model.selected)
	dirty = false
	render()
	model.select_profile(str(model.selected.get("id", "")))
	draft_changed.emit()


func selected_indices() -> PackedInt32Array:
	var result: PackedInt32Array = PackedInt32Array()
	var row: TreeItem = _tree.get_next_selected(null)
	while row != null:
		if row.get_metadata(0) is int:
			result.append(int(str(row.get_metadata(0))))
		row = _tree.get_next_selected(row)
	result.sort()
	return result


func move_selected(destination: int) -> void:
	if _tree.locked:
		return
	draft["layers"] = ModlistFormat.move(ManagerState.rows(draft.get("layers")), selected_indices(), destination)
	_selected = clampi(destination, 0, ManagerState.rows(draft.get("layers")).size() - 1)
	_edit()


func _toggle_enabled() -> void:
	var row: TreeItem = _tree.get_edited()
	if _tree.locked or row == null or not row.get_metadata(0) is int:
		return
	var layers: Array[Dictionary] = ManagerState.rows(draft.get("layers"))
	layers[int(str(row.get_metadata(0)))]["enabled"] = row.is_checked(1)
	draft["layers"] = layers
	_edit()


func save_order() -> void:
	if model.busy or not dirty:
		return
	_pending_save = draft.duplicate(true)
	var submitted: Dictionary = draft.duplicate(true)
	submitted["layers"] = ManagerListState.active_layers(draft)
	submitted.erase("collapsed")
	# Separators are indexed into the full manager list and live in its sidecar.
	if submitted["layers"] != draft.get("layers"):
		submitted["separators"] = []
	model.save_order(submitted)


func saved_response(_id: int, method: String, result: Dictionary) -> void:
	if method != "profile.save" or _pending_save.is_empty():
		return
	var profile: Dictionary = ManagerState.object(result.get("profile"))
	var active: Array[Dictionary] = ManagerListState.active_layers(_pending_save)
	if profile.get("id") == _pending_save.get("id") and profile.get("layers") == active:
		if list_state.write(_pending_save, active) != OK:
			_profile = profile.duplicate(true)
			draft = _pending_save.duplicate(true)
			dirty = true
			_pending_save = {}
			model.show_error("Could not save manager list state. Export modlist.txt to preserve disabled entries.")
			return
		draft = list_state.read(profile)
		_profile = profile.duplicate(true)
		dirty = false
		render()
		draft_changed.emit()
	_pending_save = {}

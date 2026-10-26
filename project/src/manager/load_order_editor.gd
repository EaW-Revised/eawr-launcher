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
var _available: Array[Dictionary] = []

@onready var _tree: LoadOrderTree = %Layers
@onready var _add: OptionButton = %AddLayerChoice
@onready var _label: LineEdit = %SeparatorLabel
@onready var _note: Label = %OrderNote
@onready var _name_dialog: ConfirmationDialog = %LayerNameDialog
@onready var _name_input: LineEdit = %LayerNameInput


func bind(state: ManagerModel) -> void:
	model = state
	_tree.set_column_title(0, "Load order (highest priority first)")
	_tree.set_column_title(1, "Why")
	_tree.set_column_title(2, "State")
	_tree.item_selected.connect(_selection_changed)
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
	_button("SaveOrder").pressed.connect(func() -> void: model.save_order(draft.duplicate(true)))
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
		draft = _profile.duplicate(true)
		dirty = false
		_selected = -1
	_tree.locked = model.busy or draft.is_empty()
	_tree.clear()
	var root: TreeItem = _tree.create_item()
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	var separators: Array[Dictionary] = ManagerModel.rows(draft.get("separators"))
	for index: int in layers.size() + 1:
		for separator: Dictionary in separators:
			if int(str(separator.get("before", -1))) == index:
				var heading: TreeItem = _row(root, "--- " + str(separator.get("label", "")), "separator", "display only")
				heading.set_metadata(0, {"separator": separators.find(separator)})
		if index == layers.size():
			break
		var key: String = str(layers[index].get("key", ""))
		var info: Dictionary = _info(key)
		var row: TreeItem = _row(root, model.layer_name(key),
			str(draft.get("order_source", "chain")), str(info.get("state", "unknown")))
		row.set_metadata(0, index)
		if index == _selected:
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
	for node_name: String in ["AddLayer", "AddSeparator", "RemoveSeparator", "SaveOrder", "RevertOrder"]:
		_button(node_name).disabled = _tree.locked
	_button("AddLayer").disabled = _tree.locked or _available.is_empty()
	_button("SaveOrder").disabled = _tree.locked or not dirty
	_button("RevertOrder").disabled = _tree.locked or not dirty
	_add.disabled = _tree.locked
	_label.editable = not _tree.locked
	_button("AcceptOrderWarnings").visible = model.order_check.can_accept()
	_button("AcceptOrderWarnings").disabled = model.busy
	_selection_changed()


func move_layer(source: int, destination: int) -> void:
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	if _tree.locked or source < 0 or source >= layers.size() or destination < 0 or destination >= layers.size() or source == destination:
		return
	var layer: Dictionary = layers[source]
	layers.remove_at(source)
	layers.insert(destination, layer)
	draft["layers"] = layers
	_selected = destination
	_edit()


func step(direction: int) -> void:
	move_layer(_selected, _selected + direction)


func add_layer(record: Dictionary) -> void:
	if _tree.locked:
		return
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	for layer: Dictionary in layers:
		if layer.get("key") == record.get("key"):
			return
	layers.append({"key": str(record.get("key", "")), "root": str(record.get("root", ""))})
	draft["layers"] = layers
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
	var row: TreeItem = _tree.get_selected()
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
	var row: TreeItem = _tree.get_selected()
	_selected = -1
	if row != null and row.get_metadata(0) is int:
		_selected = int(str(row.get_metadata(0)))
	_button("MoveUp").disabled = _tree.locked or _selected <= 0
	_button("MoveDown").disabled = _tree.locked or _selected < 0 or _selected >= ManagerModel.rows(draft.get("layers")).size() - 1
	_button("RemoveLayer").disabled = _tree.locked or _selected < 0
	_button("RemoveSeparator").disabled = _tree.locked or row == null or not row.get_metadata(0) is Dictionary
	_button("OpenWorkshop").disabled = workshop_url().is_empty()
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
	_name_input.text = model.layer_name(key)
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
	var layers: Array[Dictionary] = ManagerModel.rows(draft.get("layers"))
	if _selected < 0 or _selected >= layers.size():
		return ""
	var key: String = str(layers[_selected].get("key", ""))
	if not key.begins_with("workshop:"):
		return ""
	var id: String = key.trim_prefix("workshop:")
	if id.is_empty():
		return ""
	for character: String in id:
		if character < "0" or character > "9":
			return ""
	return "steam://url/CommunityFilePage/" + id


func open_workshop() -> void:
	var url: String = workshop_url()
	if not url.is_empty():
		var error: int = shell_open.call(url)
		if error != OK:
			model.show_error("Steam could not open the Workshop page (%s)." % error)


func _info(key: String) -> Dictionary:
	for info: Dictionary in model.layer_rows + model.records:
		if str(info.get("key", "")) == key:
			return info
	return {}


func _row(root: TreeItem, text: String, why: String, state: String) -> TreeItem:
	var row: TreeItem = _tree.create_item(root)
	row.set_text(0, text)
	row.set_text(1, why)
	row.set_text(2, state)
	return row


func _button(node_name: String) -> Button:
	return get_node("%" + node_name) as Button


func revert_order() -> void:
	draft = model.selected.duplicate(true)
	dirty = false
	render()
	model.select_profile(str(model.selected.get("id", "")))
	draft_changed.emit()

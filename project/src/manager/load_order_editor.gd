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
var _selected_separator: String = ""
var _rendering: bool = false
var _tree_event: bool = false
var _render_queued: bool = false
var _selected_keys: PackedStringArray = PackedStringArray()
var rows_view: OrderListRows = OrderListRows.new()
var extras: OrderListTools
var list_state: ManagerListState = ManagerListState.new()
var _pending_save: Dictionary = {}
var _available: Array[Dictionary] = []
var _builtin_request: int = -1
var _builtin_pending: bool = false
var columns_memory: ColumnMemory
var _rows_signature: Dictionary = {}

@onready var _tree: LoadOrderTree = %Layers
@onready var _add: OptionButton = %AddLayerChoice
@onready var _label: LineEdit = %SeparatorLabel
@onready var _note: Label = %OrderNote
@onready var _name_dialog: ConfirmationDialog = %LayerNameDialog
@onready var _name_input: LineEdit = %LayerNameInput

func bind(state: ManagerModel) -> void:
	model = state
	list_state = model.profile_lists.state
	model.client.response_received.connect(saved_response)
	model.client.request_failed.connect(_builtin_failed)
	extras = OrderListTools.new(self)
	var widths: PackedInt32Array = PackedInt32Array([40, 32, 32, 180, 110])
	columns_memory = ColumnMemory.attach(_tree, model.names, "layers", LoadOrderTree.SAVED_NAMES, LoadOrderTree.COL_NAME, widths)
	_tree.item_edited.connect(func() -> void: tree_action(_toggle_enabled))
	_tree.item_selected.connect(func() -> void: tree_action(_selection_changed))
	_tree.multi_selected.connect(func(_item: TreeItem, _column: int, _selected_now: bool) -> void: tree_action(_selection_changed))
	_tree.move_requested.connect(func(source: int, destination: int) -> void: tree_action(move_layer.bind(source, destination)))
	_tree.step_requested.connect(func(direction: int) -> void: tree_action(step.bind(direction)))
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
	if _tree_event:
		if not _render_queued:
			_render_queued = true
			_flush_render.call_deferred()
		return
	if model == null:
		return
	if _profile != model.selected:
		_profile = model.selected.duplicate(true)
		draft = list_state.read(_profile)
		var message: String = list_state.take_warning()
		if not message.is_empty():
			model.banner = message
		extras.collapsed = ManagerState.object(draft.get("collapsed"))
		dirty = false
		_selected = -1
		_selected_separator = ""
		_selected_keys.clear()
	_rendering = true
	_tree.locked = model.busy or model.selected_locked() or draft.is_empty()
	var signature: Dictionary = _row_inputs()
	var rebuild: bool = signature != _rows_signature
	if rebuild:
		var scroll: Vector2 = _tree.get_scroll()
		_rows_signature = signature.duplicate(true)
		rows_view.render(self)
		_tree.restore_scroll(scroll)
	_note.text = OrderStatusLine.text(model, draft, dirty)
	_note.tooltip_text = OrderStatusLine.tooltip(model, draft, dirty)
	_note.mouse_filter = Control.MOUSE_FILTER_STOP
	if WorkshopCollectionProfile.incomplete(model):
		_note.text += "\nCollection draft has unavailable members. Install them in Steam and import again, or remove them before Play."
	if not rows_view.missing.is_empty():
		_note.text += "\n" + rows_view.missing_notice()
	for node_name: String in ["AddLayer", "AddSeparator", "RemoveSeparator", "SaveOrder", "RevertOrder", "AddMenu"]:
		_button(node_name).disabled = _tree.locked
	_button("AddLayer").disabled = _tree.locked or _available.is_empty()
	_button("SaveOrder").disabled = _tree.locked or not dirty
	_button("RevertOrder").disabled = _tree.locked or not dirty
	_add.disabled = _tree.locked
	_label.editable = not _tree.locked
	_button("AcceptOrderWarnings").visible = model.order_check.can_accept()
	_button("AcceptOrderWarnings").disabled = model.busy or model.selected_locked()
	if rebuild:
		extras.render()
	_rendering = false
	_selection_changed()

func tree_action(action: Callable) -> void:
	var was_tree_event: bool = _tree_event
	_tree_event = true
	action.call()
	_tree_event = was_tree_event

func _flush_render() -> void:
	_render_queued = false
	render()

func _row_inputs() -> Dictionary:
	var names: Dictionary = {}
	for record: Dictionary in model.layer_rows + model.records + ManagerState.rows(draft.get("layers")):
		var key: String = str(record.get("key", ""))
		names[key] = model.names.display(key, str(record.get("name", "")))
	var files: Dictionary = {}
	if model.file_conflicts != null:
		files = {"ready": model.file_conflicts.ready, "layers": model.file_conflicts.layers}
	return {"draft": draft, "records": model.records, "rows": model.layer_rows,
		"names": names, "locked": _tree.locked, "dirty": dirty,
		"discovery": model.discovery_complete, "updates": model.workshop_updates,
		"files": files, "game_profile": model.game_profile, "builtin_request": _builtin_request,
		"builtin_pending": _builtin_pending, "hello": model.client.hello_result,
		"warnings": model.order_check.warnings, "diagnostics": model.order_check.diagnostics,
		"check_status": model.load_check.status()}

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

func is_locked() -> bool: # the model is busy, the profile is locked, or nothing is loaded
	return _tree.locked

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
	separators.append({"id": ManagerListState.new_separator_id(), "before": maxi(0, _selected), "label": _label.text.strip_edges()})
	draft["separators"] = separators
	_edit()

func remove_separator() -> void:
	var row: TreeItem = _tree.current_row()
	if _tree.locked or row == null or not row.get_metadata(0) is Dictionary:
		return
	var metadata: Dictionary = row.get_metadata(0)
	var separators: Array[Dictionary] = ManagerModel.rows(draft.get("separators"))
	for index: int in range(separators.size() - 1, -1, -1):
		if str(separators[index].get("id", "")) == str(metadata["separator"]):
			separators.remove_at(index)
			extras.collapsed.erase(str(metadata["separator"]))
	draft["collapsed"] = extras.collapsed.duplicate()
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
	_selected_separator = str(ManagerState.object(row.get_metadata(0)).get("separator", "")) if row != null else ""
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
	return ManagerState.object(rows_view.by_key.get(key))

func _row(root: TreeItem, text: String, why: String, state: String) -> TreeItem:
	var row: TreeItem = _tree.create_item(root)
	row.set_text(LoadOrderTree.COL_NAME, text)
	row.set_text(LoadOrderTree.COL_SOURCE, (why + " " + state).strip_edges())
	LoadOrderTree.keep_highlight_on_name(row)
	return row

func _button(node_name: String) -> Button:
	return get_node("%" + node_name) as Button

func revert_order() -> void:
	_pending_save = {}
	_selected_keys.clear()
	draft = list_state.read(model.selected)
	extras.collapsed = ManagerState.object(draft.get("collapsed"))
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
	_toggle_row(_tree.get_edited())

func _toggle_row(row: TreeItem) -> void:
	if not _tree.locked and row != null and row.get_metadata(0) is String and row.get_metadata(0) == "builtin:revised":
		if model.game_profile.is_empty() and _builtin_request < 0:
			_builtin_pending = row.is_checked(1)
			_builtin_request = model.client.request("settings.set_builtin_layer", {"key": "builtin:revised", "enabled": _builtin_pending})
			if _builtin_request < 0:
				model.show_error("Could not change the built-in mod setting.")
			else:
				render()
		return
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
	# All separator metadata belongs to the manager sidecar.
	submitted["separators"] = []
	model.save_order(submitted)

func saved_response(_id: int, method: String, result: Dictionary) -> void:
	if _id == _builtin_request and method == "settings.set_builtin_layer":
		_builtin_request = -1
		if result.get("key") != "builtin:revised" or not result.get("enabled") is bool:
			model.show_error("Invalid response: the service did not return the built-in setting.")
			return
		for row: Dictionary in model.layer_rows:
			if row.get("key") == "builtin:revised":
				row["enabled"] = result["enabled"]
		model.changed.emit()
		return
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

func _builtin_failed(id: int, method: String, code: String, message: String, _data: Dictionary) -> void:
	if id == _builtin_request and method == "settings.set_builtin_layer":
		_builtin_request = -1
		model.show_problem("%s: %s" % [PlayerWords.action(method), message], "%s - %s: %s" % [method, code, message])

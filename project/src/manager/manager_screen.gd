class_name ManagerScreen
extends VBoxContainer
## Layout is in manager.tscn; this script binds finished rows and profile editing actions.

var model: ManagerModel
var _dialog_action: String = ""
var _suggestions: Array[Dictionary] = []
var _dialog_suggestions: Array[Dictionary] = []
var _launch_profile_id: String = ""

@onready var _game: Label = %Game
@onready var _counts: Label = %Counts
@onready var _banner: Label = %Banner
@onready var _warnings: Label = %Warnings
@onready var _first: VBoxContainer = %FirstRun
@onready var _main: HBoxContainer = %ProfilesAndPlay
@onready var _suggested: Tree = %Suggested
@onready var _profiles: ItemList = %Profiles
@onready var _layers: Tree = %Layers
@onready var _heading: Label = %ProfileName
@onready var _mode: OptionButton = %Mode
@onready var _render: OptionButton = %RenderThread
@onready var _fps: SpinBox = %FPS
@onready var _use_my_fps: CheckBox = %UseMyFPS
@onready var _dialog: ConfirmationDialog = %ProfileDialog
@onready var _name: LineEdit = %NameInput
@onready var _leaf: OptionButton = %Leaf
@onready var _delete: ConfirmationDialog = %DeleteDialog


func bind(state: ManagerModel) -> void:
	model = state
	model.changed.connect(render)
	_button("Create").pressed.connect(_create_selected)
	_button("Skip").pressed.connect(model.skip)
	_button("Refresh").pressed.connect(model.refresh)
	_profiles.item_selected.connect(func(index: int) -> void:
		model.select_profile(str(model.profiles[index].get("id", ""))))
	_button("New").pressed.connect(func() -> void: _edit("New"))
	_button("Copy").pressed.connect(func() -> void: _edit("Copy"))
	_button("Rename").pressed.connect(func() -> void: _edit("Rename"))
	_button("Delete").pressed.connect(func() -> void:
		_delete.dialog_text = "Delete profile '%s'? Installed mods are kept." % str(model.selected.get("name", ""))
		_delete.popup_centered())
	_delete.confirmed.connect(model.delete_profile)
	_dialog.confirmed.connect(_confirm_edit)
	_button("SaveLaunch").pressed.connect(func() -> void: _save_launch(false))
	_button("Play").pressed.connect(func() -> void: _save_launch(true))
	_use_my_fps.toggled.connect(func(use_my_setting: bool) -> void:
		_fps.editable = not _mode.disabled and not use_my_setting)
	_suggested.set_column_title(0, "Suggested profile")
	_suggested.set_column_title(1, "Leaf key")
	_suggested.item_edited.connect(_update_create)
	_layers.set_column_title(0, "Layers (leaf first)")
	_layers.set_column_title(1, "Why")
	_layers.set_column_title(2, "State")
	render()


func render() -> void:
	if model == null:
		return
	_game.text = "Forces of Corruption: " + ("found (%s)" % str(model.game.get("kind", "other"))
		if not model.game_root().is_empty() else "not found")
	if not model.game_checked:
		var state: ModsServiceClient.State = model.client.state
		var status: String = "checking..."
		if state == ModsServiceClient.State.CONNECTING:
			status = "connecting to service..."
		elif state != ModsServiceClient.State.READY:
			status = "unknown (service not connected)"
		_game.text = "Forces of Corruption: " + status
	var diagnostics: Array[Dictionary] = ManagerModel.rows(model.game.get("diagnostics"))
	for diagnostic: Dictionary in diagnostics:
		_game.text += " - %s: %s" % [str(diagnostic.get("code", "")), str(diagnostic.get("message", ""))]
	var counts: Dictionary = {"workshop": 0, "mods-folder": 0, "manual": 0}
	for record: Dictionary in model.records:
		var kind: String = str(record.get("kind", "manual"))
		counts[kind] = int(str(counts.get(kind, 0))) + 1
	_counts.text = "All installed: Workshop %s | Mods folder %s | Manual %s%s" % [
		str(counts["workshop"]), str(counts["mods-folder"]), str(counts["manual"]),
		" - Working..." if model.busy else ""]
	if not model.discovery_complete:
		_counts.text = "All installed: discovering..." if model.client.state == ModsServiceClient.State.READY else "All installed: unknown"
	_banner.text = model.banner
	_banner.visible = not model.banner.is_empty()
	_render_warnings()
	_first.visible = model.loaded and model.first_run
	_main.visible = model.loaded and not model.first_run
	_button("Refresh").disabled = model.busy
	if _first.visible:
		_render_suggestions()
	else:
		_render_profiles()
	for button_name: String in ["Copy", "Rename", "Delete", "SaveLaunch"]:
		var button: Button = get_node("%" + button_name) as Button
		button.disabled = model.busy or model.selected.is_empty()
	_button("New").disabled = model.busy or model.game_root().is_empty()
	_update_create()
	_profiles.mouse_filter = Control.MOUSE_FILTER_IGNORE if model.busy else Control.MOUSE_FILTER_STOP
	_profiles.focus_mode = Control.FOCUS_NONE if model.busy else Control.FOCUS_ALL
	_button("Skip").disabled = model.busy
	_button("Play").disabled = not model.can_play()
	_mode.disabled = model.busy or model.selected.is_empty()
	_render.disabled = _mode.disabled
	_use_my_fps.disabled = _mode.disabled
	_fps.editable = not _mode.disabled and not _use_my_fps.button_pressed
	_focus_order()


func _render_suggestions() -> void:
	var items: Array[Dictionary] = model.suggestions()
	if items == _suggestions:
		return
	_suggestions = items
	_suggested.clear()
	var root: TreeItem = _suggested.create_item()
	for suggestion: Dictionary in items:
		var row: TreeItem = _suggested.create_item(root)
		row.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
		row.set_editable(0, true)
		row.set_checked(0, true)
		row.set_text(0, str(suggestion.get("name", "")))
		row.set_text(1, str(suggestion.get("leaf", "")))


func _render_profiles() -> void:
	_profiles.clear()
	var selected_id: String = str(model.selected.get("id", ""))
	for profile: Dictionary in model.profiles:
		var index: int = _profiles.add_item("%s - %s" % [str(profile.get("name", "")), str(profile.get("status", "unknown"))])
		if str(profile.get("id", "")) == selected_id:
			_profiles.select(index)
	_heading.text = str(model.selected.get("name", "Select or create a profile"))
	_layers.clear()
	var root: TreeItem = _layers.create_item()
	for layer: Dictionary in model.layer_rows:
		_add_layer(root, str(layer.get("name", layer.get("key", ""))),
			str(layer.get("why", "unknown")), str(layer.get("state", "unknown")))
	_add_layer(root, "Forces of Corruption", "always last (fixed)", "base game")
	_add_layer(root, "Empire at War", "always last (fixed)", "base game")
	# Changes to counts, errors or the same profile must not discard the editor's draft.
	if not selected_id.is_empty() and selected_id != _launch_profile_id:
		_launch_profile_id = selected_id
		var launch: Dictionary = ManagerModel.object(model.selected.get("launch"))
		_mode.select(0)
		_render.select(1 if str(launch.get("render_thread")) == "separate" else 0)
		_use_my_fps.set_pressed_no_signal(launch.get("frame_rate_limit") == null)
		if launch.get("frame_rate_limit") != null:
			_fps.value = float(str(launch.get("frame_rate_limit")))


func _add_layer(root: TreeItem, name_text: String, why: String, state: String) -> void:
	var row: TreeItem = _layers.create_item(root)
	row.set_text(0, name_text)
	row.set_text(1, why)
	row.set_text(2, state)


func _create_selected() -> void:
	var chosen: Array[Dictionary] = []
	var row: TreeItem = _suggested.get_root().get_first_child()
	var index: int = 0
	while row != null:
		if row.is_checked(0):
			chosen.append(_suggestions[index])
		index += 1
		row = row.get_next()
	model.create(chosen)


func _edit(action: String) -> void:
	_dialog_action = action
	_dialog.title = action + " profile"
	_name.text = "" if action == "New" else str(model.selected.get("name", "")) + (" copy" if action == "Copy" else "")
	_leaf.visible = action == "New"
	_leaf.clear()
	_dialog_suggestions = model.suggestions()
	for item: Dictionary in _dialog_suggestions:
		_leaf.add_item(str(item.get("name", "")))
	_dialog.popup_centered()
	_name.grab_focus()


func _confirm_edit() -> void:
	var name_text: String = _name.text.strip_edges()
	if name_text.is_empty():
		model.show_error("Enter a profile name.")
		return
	match _dialog_action:
		"New":
			var item: Dictionary = _dialog_suggestions[_leaf.selected].duplicate()
			item["name"] = name_text
			model.create([item])
		"Copy": model.copy_profile(name_text)
		"Rename": model.rename_profile(name_text)


func _save_launch(play: bool) -> void:
	model.save_launch("front-end", "separate" if _render.selected == 1 else "safe", int(_fps.value), play, _use_my_fps.button_pressed)


func _focus_order() -> void:
	var controls: Array[Control] = []
	var names: Array[String] = ["Refresh", "Suggested", "Create", "Skip", "Profiles", "New", "Copy",
		"Rename", "Delete", "Layers", "Mode", "RenderThread", "UseMyFPS", "FPS", "SaveLaunch", "Play"]
	for control_name: String in names:
		var control: Control = get_node("%" + control_name) as Control
		if control.is_visible_in_tree():
			if control is SpinBox:
				var spin: SpinBox = control
				controls.append(spin.get_line_edit())
			else:
				controls.append(control)
	for index: int in controls.size():
		var before: NodePath = controls[index].get_path_to(controls[(index - 1 + controls.size()) % controls.size()])
		var after: NodePath = controls[index].get_path_to(controls[(index + 1) % controls.size()])
		controls[index].focus_previous = before
		controls[index].focus_next = after
		controls[index].focus_neighbor_top = before
		controls[index].focus_neighbor_left = before
		controls[index].focus_neighbor_bottom = after
		controls[index].focus_neighbor_right = after
	if not controls.is_empty() and get_viewport().gui_get_focus_owner() == null:
		controls[0].grab_focus()


func _button(node_name: String) -> Button:
	return get_node("%" + node_name) as Button


func _render_warnings() -> void:
	var messages: PackedStringArray = PackedStringArray()
	for warning: Dictionary in model.discovery_warnings:
		messages.append("%s: %s" % [str(warning.get("code", "")), str(warning.get("message", ""))])
	for record: Dictionary in model.records:
		for warning: Dictionary in ManagerModel.rows(record.get("warnings")):
			messages.append("%s - %s: %s" % [str(record.get("name", "")),
				str(warning.get("code", "")), str(warning.get("message", ""))])
	_warnings.text = "\n".join(messages)
	_warnings.visible = not messages.is_empty()


func _update_create() -> void:
	var any_selected: bool = false
	var root: TreeItem = _suggested.get_root()
	if root != null:
		var row: TreeItem = root.get_first_child()
		while row != null:
			any_selected = any_selected or row.is_checked(0)
			row = row.get_next()
	_button("Create").disabled = model.busy or model.game_root().is_empty() or not any_selected

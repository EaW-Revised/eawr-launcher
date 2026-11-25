class_name ManagerScreen
extends VBoxContainer
## Layout is in manager.tscn; this script binds finished rows and profile editing actions.
var model: ManagerModel
var _files_started: bool = false
var _dialog_action: String = ""
var _suggestions: Array[Dictionary] = []
var _dialog_suggestions: Array[Dictionary] = []
var _launch_profile_id: String = ""
var shell_open: Callable = OS.shell_open
var _pending_action: Callable = Callable()
var _waiting_for_order: bool = false
var _checking: bool = false
var _unchecked_profile: Dictionary = {}
## Hardware threads of this PC; tests inject a value instead of reading the real one.
var processor_count: int = OS.get_processor_count()

@onready var _load_check: LoadCheckView = %LoadCheck
@onready var _conflicts: FileConflictsView = %Conflicts
@onready var _files: FileConflictsView = %Files
@onready var _game: Label = %Game
@onready var _counts: Label = %Counts
@onready var _banner: Label = %Banner
@onready var _warnings: Label = %Warnings
@onready var _first: VBoxContainer = %FirstRun
@onready var _suggested: Tree = %Suggested
@onready var _picker: MiddleOptionButton = %ProfilePicker
@onready var _profiles: ItemList = %Profiles
@onready var _order: LoadOrderEditor = %LoadOrder
@onready var _heading: Label = %ProfileName
@onready var _mode: OptionButton = %Mode
@onready var _render: OptionButton = %RenderThread
@onready var _render_warning: Label = %RenderWarning
@onready var _thread_warning: Label = %ThreadWarning
@onready var _fps: SpinBox = %FPS
@onready var _use_my_fps: CheckBox = %UseMyFPS
@onready var _no_fog: CheckBox = %NoFog
@onready var _dialog: ConfirmationDialog = %ProfileDialog
@onready var _name: LineEdit = %NameInput
@onready var _leaf: MiddleOptionButton = %Leaf
@onready var _delete: ConfirmationDialog = %DeleteDialog
@onready var _unsaved: ConfirmationDialog = %UnsavedOrderDialog
@onready var _unchecked: ConfirmationDialog = %UncheckedOrderDialog

func bind(state: ManagerModel) -> void:
	model = state
	model.changed.connect(render)
	_button("AddMenu").pressed.connect(func() -> void:
		(%AddPopup as PopupPanel).popup_centered()
		_focus_order())
	(%AddPopup as PopupPanel).popup_hide.connect(_focus_order)
	_render.item_selected.connect(func(_index: int) -> void: _update_render_warning())
	(%Details as TabContainer).tab_changed.connect(func(_tab: int) -> void: render())
	_button("Create").pressed.connect(_create_selected)
	_button("Skip").pressed.connect(model.skip)
	_button("Refresh").pressed.connect(func() -> void: _guard(model.refresh))
	_button("BrowseWorkshop").pressed.connect(_browse_workshop)
	_button("CopyBanner").pressed.connect(copy_banner)
	_picker.item_selected.connect(func(index: int) -> void: _profiles.item_selected.emit(index))
	_profiles.item_selected.connect(func(index: int) -> void:
		var id: String = str(model.profiles[index].get("id", ""))
		_guard(func() -> void: model.select_profile(id)))
	_button("New").pressed.connect(func() -> void: _guard(func() -> void: _edit("New")))
	_button("Copy").pressed.connect(func() -> void: _guard(func() -> void: _edit("Copy")))
	_button("Rename").pressed.connect(func() -> void: _guard(func() -> void: _edit("Rename")))
	_button("Delete").pressed.connect(func() -> void: _guard(_confirm_delete))
	_delete.confirmed.connect(model.delete_profile)
	_dialog.confirmed.connect(_confirm_edit)
	_button("SaveLaunch").pressed.connect(func() -> void: _save_launch(false))
	_button("ClearStaleState").pressed.connect(func() -> void: model.clear_stale_requested.emit())
	_button("Play").pressed.connect(func() -> void: _save_launch(true))
	var thread_option: CheckBox = %ThreadWarningOption
	thread_option.set_pressed_no_signal(model.names.thread_warning_enabled())
	thread_option.toggled.connect(func(value: bool) -> void:
		if not model.names.set_thread_warning_enabled(value):
			thread_option.set_pressed_no_signal(model.names.thread_warning_enabled())
			model.show_error("The hardware thread warning setting could not be saved in the launcher settings.")
		_update_thread_warning())
	var check_before_play: CheckBox = %CheckBeforePlay
	check_before_play.set_pressed_no_signal(model.names.check_mods_before_playing())
	check_before_play.toggled.connect(func(value: bool) -> void:
		if not model.names.set_check_mods_before_playing(value):
			check_before_play.set_pressed_no_signal(model.names.check_mods_before_playing())
			model.show_error("The Check mods before playing setting could not be saved in the launcher settings."))
	_use_my_fps.toggled.connect(func(use_my_setting: bool) -> void:
		_fps.editable = not _mode.disabled and not use_my_setting)
	_suggested.set_column_title(0, "Suggested profile")
	_suggested.set_column_title(1, "Leaf key")
	_suggested.item_edited.connect(_update_create)
	_order.bind(model)
	(%ProfilesAndPlay as VisibleSplit).remember(model.names)
	_load_check.bind(model)
	if model.file_conflicts == null:
		model.file_conflicts = FileConflictsModel.new(model.client, model.load_check)
	if model.file_contributions == null:
		model.file_contributions = FileConflictsModel.new(model.client, model.load_check, true)
	_conflicts.bind(model)
	_files.bind(model)
	(%Records as RecordsView).bind(model)
	model.file_conflicts.changed.connect(_order.render)
	_order.draft_changed.connect(render)
	_unsaved.add_button("Discard", false, "discard")
	_unsaved.confirmed.connect(func() -> void: _continue_order(true))
	_unsaved.custom_action.connect(func(action: String) -> void:
		if action == "discard":
			_unsaved.hide()
			_continue_order(false))
	_unsaved.canceled.connect(func() -> void: _pending_action = Callable())
	model.unchecked_play_requested.connect(func(profile: Dictionary) -> void:
		_unchecked_profile = profile.duplicate(true)
		_unchecked.popup_centered())
	_unchecked.confirmed.connect(func() -> void:
		if not _order.dirty:
			model.play_unchecked(_unchecked_profile)
		_unchecked_profile = {})
	_unchecked.canceled.connect(func() -> void: _unchecked_profile = {})
	render()

func render() -> void:
	if model == null:
		return
	_update_thread_warning()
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
	_game.tooltip_text = _game.text
	_counts.text = "All installed: Workshop %s | Mods folder %s | Manual %s%s" % [
		str(counts["workshop"]), str(counts["mods-folder"]), str(counts["manual"]),
		" - Working..." if model.busy else ""]
	if not model.discovery_complete:
		_counts.text = "All installed: discovering..." if model.client.state == ModsServiceClient.State.READY else "All installed: unknown"
	_render_banner()
	_render_warnings()
	_first.visible = model.loaded and model.first_run
	(%ProfilesAndPlay as VisibleSplit).visible = model.loaded and not model.first_run
	_button("Refresh").disabled = model.busy
	if _first.visible:
		_render_suggestions()
	else:
		_render_profiles()
	for button_name: String in ["Copy", "Rename", "Delete"]:
		var button: Button = get_node("%" + button_name) as Button
		button.disabled = model.busy or model.selected.is_empty() or (button_name != "Copy" and model.selected_locked())
	_button("New").disabled = model.busy or model.game_root().is_empty()
	_update_create()
	_picker.disabled = model.busy
	_profiles.mouse_filter = Control.MOUSE_FILTER_IGNORE if model.busy else Control.MOUSE_FILTER_STOP
	_profiles.focus_mode = Control.FOCUS_NONE if model.busy else Control.FOCUS_ALL
	_button("Skip").disabled = model.busy
	_button("Play").disabled = not model.can_request_play() or _order.dirty
	_button("Play").text = "Play another instance" if model.instances != null and model.instances.count() > 0 else "PLAY"
	_button("Play").tooltip_text = "Instance limit reached." if model.instances != null and model.instances.count() >= model.names.max_instances() else ""
	_button("SaveLaunch").disabled = model.busy or model.selected_locked() or model.selected.is_empty() or _order.dirty
	_mode.disabled = model.busy or model.selected_locked() or model.selected.is_empty()
	_render.disabled = _mode.disabled
	_use_my_fps.disabled = _mode.disabled
	_no_fog.disabled = _mode.disabled
	_fps.editable = not _mode.disabled and not _use_my_fps.button_pressed
	if model.load_check.active and not _checking:
		(%Details as TabContainer).current_tab = 1
	_checking = model.load_check.active
	_render_banner()
	_load_check.draft_dirty = _order.dirty
	_load_check.render()
	model.file_conflicts.sync(model.selected, model.busy or model.game_root().is_empty(), _order.dirty)
	_files_started = _files_started or _files.is_visible_in_tree()
	model.file_contributions.sync(model.selected, model.busy or model.game_root().is_empty() or not _files_started, _order.dirty)
	(%Records as RecordsView).sync(model.busy or model.game_root().is_empty() or _order.dirty or model.load_check.active)
	_focus_order()
	if _waiting_for_order and not model.busy:
		_waiting_for_order = false
		var action: Callable = _pending_action
		_pending_action = Callable()
		if not _order.dirty and action.is_valid():
			action.call()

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
		row.set_text(0, str(suggestion.get("label", suggestion.get("name", ""))))
		row.set_text(1, str(suggestion.get("leaf", "")))


func _render_profiles() -> void:
	_profiles.clear()
	_picker.clear()
	var selected_id: String = str(model.selected.get("id", ""))
	for profile: Dictionary in model.profiles:
		var status: String = str(profile.get("status", "unknown"))
		if model.unchecked_profiles.get(str(profile.get("id", "")), false) == true:
			status += " - order not checked"
		var lock: String = model.lock_note(str(profile.get("id", "")))
		if not lock.is_empty():
			status += " - " + lock
		var index: int = _profiles.add_item("%s - %s" % [str(profile.get("name", "")), status])
		_picker.add_item("%s - %s" % [str(profile.get("name", "")), status])
		if str(profile.get("id", "")) == selected_id:
			_profiles.select(index)
			_picker.select(index)
	_picker.refit()
	_heading.text = str(model.selected.get("name", "Select or create a profile"))
	_heading.tooltip_text = _heading.text
	_order.render()
	# Changes to counts, errors or the same profile must not discard the editor's draft.
	if not selected_id.is_empty() and selected_id != _launch_profile_id:
		_launch_profile_id = selected_id
		var launch: Dictionary = ManagerModel.object(model.selected.get("launch"))
		_mode.select(0)
		_render.select(0 if str(launch.get("render_thread", "separate")) == "safe" else 1)
		_update_render_warning()
		_use_my_fps.set_pressed_no_signal(launch.get("frame_rate_limit") == null)
		_no_fog.set_pressed_no_signal(LaunchFlags.enabled(launch, "no_fog"))
		if launch.get("frame_rate_limit") != null:
			_fps.value = float(str(launch.get("frame_rate_limit")))


func _update_thread_warning() -> void:
	## Non-blocking notice only; Play is never gated on it.
	_thread_warning.visible = processor_count < 8 and model.names.thread_warning_enabled()


func _update_render_warning() -> void:
	## Safe is unsupported but still selectable: warn, never refuse.
	_render_warning.visible = _render.selected == 0


func _browse_workshop() -> void:
	var error: int = shell_open.call("steam://url/SteamWorkshopPage/32470")
	if error != OK:
		model.show_error("Steam could not open the EaW Workshop (%s)." % error)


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
		_leaf.add_item(str(item.get("label", item.get("name", ""))))
	_leaf.refit()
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
	model.save_launch("front-end", "separate" if _render.selected == 1 else "safe", int(_fps.value), play, _use_my_fps.button_pressed, _no_fog.button_pressed)


func _focus_order() -> void:
	var controls: Array[Control] = []
	var names: Array[String] = ["ClearStaleState", "ProfilePicker", "BrowseWorkshop", "Refresh", "Suggested", "Create", "Skip", "Profiles", "New", "Copy",
		"Rename", "Delete", "Filter", "ImportModlist", "ExportModlist", "Layers", "MoveUp", "MoveDown", "RemoveLayer", "RenameLayer", "ResetLayerName", "OpenWorkshop", "AddMenu",
		"AddLayerChoice", "AddLayer", "SeparatorLabel", "AddSeparator", "RemoveSeparator", "SaveOrder",
		"RevertOrder", "AcceptOrderWarnings", "Details", "LayerDetails", "Mode", "RenderThread", "UseMyFPS", "FPS", "NoFog", "SaveLaunch", "CheckBeforePlay", "ThreadWarningOption", "SteamNames", "RefreshSteamNames", "Play"]
	if (%AddPopup as PopupPanel).visible:
		names = ["AddLayerChoice", "AddLayer", "SeparatorLabel", "AddSeparator", "RemoveSeparator"]
	for control_name: String in names:
		if control_name == "Play" and (%Records as RecordsView).is_visible_in_tree():
			controls.append_array((%Records as RecordsView).focus_controls())
		if control_name == "Play" and _files.is_visible_in_tree():
			controls.append_array(_files.focus_controls())
		if control_name == "Play" and _conflicts.is_visible_in_tree():
			controls.append_array(_conflicts.focus_controls())
		if control_name == "Play" and _load_check.is_visible_in_tree():
			for button_name: String in ["RunLoadCheck", "CancelLoadCheck", "SkipLoadCheck", "LoadCheckDetails"]:
				var button: Button = _load_check.get_node("%" + button_name) as Button
				if not button.disabled:
					controls.append(button)
		var control: Control = get_node("%" + control_name) as Control
		if control.is_visible_in_tree():
			if control is TabContainer:
				var tabs: TabContainer = control
				controls.append(tabs.get_tab_bar())
			elif control is SpinBox:
				var spin: SpinBox = control
				controls.append(spin.get_line_edit())
			else:
				controls.append(control)
	var clean: Control = get_node_or_null("RunningPanel/CleanInstances") as Control
	if clean != null and clean.is_visible_in_tree(): controls.append(clean)
	for index: int in controls.size():
		var before: NodePath = controls[index].get_path_to(controls[(index - 1 + controls.size()) % controls.size()])
		var after: NodePath = controls[index].get_path_to(controls[(index + 1) % controls.size()])
		controls[index].focus_previous = before
		controls[index].focus_next = after
		controls[index].focus_neighbor_top = before
		controls[index].focus_neighbor_left = before
		controls[index].focus_neighbor_bottom = after
		controls[index].focus_neighbor_right = after
	if not controls.is_empty() and controls[0].get_viewport().gui_get_focus_owner() == null:
		controls[0].grab_focus()

func _button(node_name: String) -> Button:
	return get_node("%" + node_name) as Button


func _render_warnings() -> void:
	var messages: PackedStringArray = PackedStringArray()
	for warning: Dictionary in model.discovery_warnings:
		messages.append("%s: %s" % [str(warning.get("code", "")), str(warning.get("message", ""))])
	for record: Dictionary in model.records:
		for warning: Dictionary in ManagerModel.rows(record.get("warnings")):
			messages.append("%s - %s: %s" % [model.layer_name(str(record.get("key", ""))),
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


func _guard(action: Callable) -> void:
	if not _order.dirty:
		action.call()
		return
	_pending_action = action
	_unsaved.popup_centered()
	render()


func _continue_order(save: bool) -> void:
	_waiting_for_order = true
	if save:
		_order.save_order()
	else:
		_order.revert_order()


func _confirm_delete() -> void:
	_delete.dialog_text = "Delete profile '%s'? Installed mods are kept." % str(model.selected.get("name", ""))
	_delete.popup_centered()


func copy_banner() -> void:
	ManagerBanner.copy(_banner, _game)


func _render_banner() -> void:
	ManagerBanner.render(model, _banner, _unchecked, _button("CopyBanner"), _button("ClearStaleState"))
	_unchecked_profile = {} if not model.download_note().is_empty() else _unchecked_profile

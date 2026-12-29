class_name ManagerScreen
extends VBoxContainer
## Layout is in manager.tscn; this script binds finished rows and profile editing actions.
var model: ManagerModel
var _game_folder: FileDialog
var _choose_game: Button
## Profile statuses the service sends (`ok`, `missing`, `unknown`, ...) as picker rows say them; others lose "_" only.
const PROFILE_STATUS: Dictionary = {"ok": "ready", "missing": "mod missing", "unknown": "not checked yet", "invalid": "cannot load"}
var _files_started: bool = false
var _dialog_action: String = ""
var first_run_card: FirstRunCard = FirstRunCard.new()
var _dialog_suggestions: Array[Dictionary] = []
var _launch_profile_id: String = ""
var shell_open: Callable = OS.shell_open
var _pending_action: Callable = Callable()
var _waiting_for_order: bool = false
var _unchecked_profile: Dictionary = {}
## Hardware threads of this PC (tests inject a value). The thread warning never gates Play.
var processor_count: int = OS.get_processor_count()
## Top-bar menus (ADD_ZIP is the hook for the zip import).
var menus: TopMenus = TopMenus.new()
@onready var _arguments: LineEdit = %LaunchArguments
@onready var _load_check: LoadCheckView = %LoadCheck
@onready var _conflicts: FileConflictsView = %Conflicts
@onready var _files: FileConflictsView = %Files
@onready var _game: Label = %Game
@onready var _counts: Label = %Counts
@onready var _banner: Label = %Banner
@onready var _warnings: Label = %Warnings
@onready var _first: VBoxContainer = %FirstRun
@onready var _picker: MiddleOptionButton = %ProfilePicker
@onready var _profiles: ItemList = %Profiles
@onready var _order: LoadOrderEditor = %LoadOrder
@onready var _heading: Label = %ProfileName
@onready var _thread_warning: Label = %ThreadWarning
@onready var _fps: SpinBox = %FPS
@onready var _use_my_fps: CheckBox = %UseMyFPS
@onready var _no_fog: CheckBox = %NoFog
@onready var _skip_intros: CheckBox = %SkipIntros
@onready var _render: RenderRow = RenderRow.new(%RenderRow as Control, %RenderDriver as OptionButton)
var _game_files: GameFilesRow = null
@onready var _dialog: ConfirmationDialog = %ProfileDialog
@onready var _name: LineEdit = %NameInput
@onready var _leaf: MiddleOptionButton = %Leaf
@onready var _delete: ConfirmationDialog = %DeleteDialog
@onready var _unsaved: ConfirmationDialog = %UnsavedOrderDialog
@onready var _unchecked: ConfirmationDialog = %UncheckedOrderDialog
func bind(state: ManagerModel) -> void:
	model = state
	if HostPlatform.posix():
		_choose_game = Button.new()
		_choose_game.text = "Choose game folder"
		%Game.get_parent().add_child(_choose_game)
		_game_folder = FileDialog.new()
		_game_folder.access = FileDialog.ACCESS_FILESYSTEM
		_game_folder.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		_game_folder.title = "Choose Forces of Corruption folder"
		add_child(_game_folder)
		_choose_game.pressed.connect(func() -> void: _game_folder.popup_centered_ratio(0.75))
		_game_folder.dir_selected.connect(model.choose_game_folder)
	model.changed.connect(render)
	# Labels ignore the mouse by default, which silences their tooltips (the full game line, the full profile name).
	_game.mouse_filter = Control.MOUSE_FILTER_PASS
	_heading.mouse_filter = Control.MOUSE_FILTER_PASS
	_button("AddMenu").pressed.connect(func() -> void:
		AddPopupPlace.open(%AddPopup as PopupPanel, _button("AddMenu"), _order)
		_focus_order())
	(%AddPopup as PopupPanel).popup_hide.connect(_focus_order)
	var profile_menu: MenuButton = %ProfileMenu
	var workshop_menu: MenuButton = %WorkshopMenu
	menus.bind(profile_menu, workshop_menu)
	menus.chosen.connect(_menu_chosen)
	ZipImportController.attach(self, model)
	ManualFolderController.attach(self, model)
	PlayStyle.apply(_button("Play"))
	_game_files = GameFilesRow.new(self, model)
	(%Details as TabContainer).tab_changed.connect(func(_tab: int) -> void: render())
	first_run_card.bind(self, model)
	AdvancedMode.bind(%AdvancedMode as CheckBox, model, render)
	SteamStartControl.attach(self, model)
	(_first.get_node("%GuidePlay") as Button).pressed.connect(func() -> void: _button("Play").pressed.emit())
	(_first.get_node("%GuideReview") as Button).pressed.connect(model.guide_next)
	(_first.get_node("%GuideRetry") as Button).pressed.connect(_order.save_order)
	_button("Refresh").pressed.connect(func() -> void: _guard(_order.extras.refresh_all))
	_button("CopyBanner").pressed.connect(copy_banner)
	ServiceProblem.bind(self)
	_button("WarningDetails").pressed.connect(func() -> void: ManagerBanner.show_warning_details(_button("WarningDetails"), %WarningDetailsDialog as AcceptDialog))
	_picker.item_selected.connect(func(index: int) -> void: _profiles.item_selected.emit(index))
	_profiles.item_selected.connect(func(index: int) -> void:
		var id: String = str(model.profiles[index].get("id", ""))
		_guard(func() -> void: model.select_profile(id)))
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
		_fps.editable = not _launch_locked() and not use_my_setting)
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
	_order.draft_changed.connect(func() -> void:
		var was_add: bool = model.guide_step == 2
		model.guide_observe(_order.draft)
		if was_add and model.guide_step == 3 and _order.dirty:
			_order.save_order.call_deferred()
		render())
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
	if _choose_game != null:
		_choose_game.visible = model.game_checked and model.game_root().is_empty()
		_choose_game.disabled = model.busy
	_game.text = "Forces of Corruption: " + (GameFilesRow.found_text(model.game) if not model.game_root().is_empty() else "not found")
	if not model.game_checked:
		var state: ModsServiceClient.State = model.client.state
		var status: String = "checking..."
		if state == ModsServiceClient.State.CONNECTING:
			status = "connecting to service..."
		elif state != ModsServiceClient.State.READY:
			status = "unknown until the mods service connects"
		_game.text = "Forces of Corruption: " + status
	# The line shows the service's messages; Copy also takes their codes (#98).
	var copy: String = _game.text
	for diagnostic: Dictionary in ManagerModel.rows(model.game.get("diagnostics")):
		_game.text += " - " + str(diagnostic.get("message", ""))
		copy += " - %s: %s" % [str(diagnostic.get("code", "")), str(diagnostic.get("message", ""))]
	_game.set_meta("copy_text", copy)
	var counts: Dictionary = {"workshop": 0, "mods-folder": 0, "manual": 0}
	for record: Dictionary in model.records:
		var kind: String = str(record.get("kind", "manual"))
		counts[kind] = int(str(counts.get(kind, 0))) + 1
	_game.tooltip_text = _game.text
	_counts.text = installed_text(counts, model.busy)
	if not model.discovery_complete:
		_counts.text = "All installed: discovering..." if model.client.state == ModsServiceClient.State.READY else "All installed: unknown"
	_render_banner()
	ManagerBanner.render_warnings(model, _warnings)
	_first.visible = model.loaded and model.first_run and model.guide_step > 0
	(%ProfilesAndPlay as VisibleSplit).visible = model.loaded and not _first.visible
	var first_step: bool = _first.visible and model.guide_step == 1
	_button("Refresh").disabled = model.busy or first_step
	(_button("ProfileMenu") as MenuButton).disabled = first_step
	(_button("WorkshopMenu") as MenuButton).disabled = first_step
	_button("AddZip").disabled = first_step or not (get_node("ZipImport") as ZipImportController).unavailable_reason().is_empty()
	if _first.visible:
		first_run_card.render()
	_render_profiles()
	menus.set_disabled(TopMenus.NEW_COPY, model.busy or model.selected.is_empty())
	menus.set_disabled(TopMenus.RENAME, model.busy or model.selected.is_empty() or model.selected_locked() or model.selected_is_builtin())
	menus.set_disabled(TopMenus.DELETE, model.busy or model.selected.is_empty() or model.selected_locked() or model.selected_is_builtin())
	menus.set_tooltip(TopMenus.RENAME, ManagerState.BUILTIN_FIXED if model.selected_is_builtin() else "")
	menus.set_tooltip(TopMenus.DELETE, ManagerState.BUILTIN_FIXED if model.selected_is_builtin() else "")
	menus.set_disabled(TopMenus.IMPORT_LIST, _order.extras.is_locked())
	menus.set_disabled(TopMenus.EXPORT_LIST, _order.extras.is_locked())
	menus.set_disabled(TopMenus.NEW_PROFILE, model.busy or model.game_root().is_empty())
	if model.profiles.is_empty():
		_picker.clear()
		_picker.add_item("No profile yet")
	_picker.disabled = model.busy or first_step
	_profiles.mouse_filter = Control.MOUSE_FILTER_IGNORE if model.busy else Control.MOUSE_FILTER_STOP
	_profiles.focus_mode = Control.FOCUS_NONE if model.busy else Control.FOCUS_ALL
	_button("Play").disabled = model.guide_step == 2 or not model.can_request_play() or _order.dirty
	_button("Play").text = "Play another instance" if model.instances != null and model.instances.count() > 0 else "▶ PLAY"
	_button("Play").tooltip_text = "Add a mod first." if model.guide_step == 2 else (PlayReason.text(model, _order.dirty) if _button("Play").disabled else "")
	var recover_order: bool = model.guide_step == 3 and _order.dirty and not model.busy
	(_first.get_node("%GuideReview") as Button).visible = recover_order
	(_first.get_node("%GuideRetry") as Button).visible = recover_order
	(_first.get_node("%GuidePlay") as Button).disabled = _button("Play").disabled
	(_first.get_node("%GuidePlay") as Button).tooltip_text = _button("Play").tooltip_text
	_button("SaveLaunch").disabled = model.busy or model.selected_locked() or model.selected.is_empty() or _order.dirty
	var launch_locked: bool = _launch_locked()
	_use_my_fps.disabled = launch_locked
	_no_fog.disabled = launch_locked
	_arguments.editable = not launch_locked
	_skip_intros.disabled = launch_locked
	_render.show_for(model.selected, launch_locked)
	_game_files.show_for(model.selected, launch_locked)
	_fps.editable = not launch_locked and not _use_my_fps.button_pressed
	_render_banner()
	_load_check.draft_dirty = _order.dirty
	_load_check.render()
	model.file_conflicts.sync(model.selected, model.busy or model.game_root().is_empty(), _order.dirty)
	_files_started = _files_started or _files.is_visible_in_tree()
	model.file_contributions.sync(model.selected, model.busy or model.game_root().is_empty() or not _files_started, _order.dirty)
	(%Records as RecordsView).sync(model.busy or model.game_root().is_empty() or _order.dirty or model.load_check.active)
	AdvancedMode.apply(%Details as TabContainer, model)
	_focus_order()
	if _waiting_for_order and not model.busy:
		_waiting_for_order = false
		var action: Callable = _pending_action
		_pending_action = Callable()
		if not _order.dirty and action.is_valid():
			action.call()

## "All installed: 3 mods (Workshop 0 | Mods folder 3 | Manual 0)", with the busy note at the end.
static func installed_text(counts: Dictionary, busy: bool) -> String:
	var workshop: int = int(str(counts.get("workshop", 0)))
	var folder: int = int(str(counts.get("mods-folder", 0)))
	var manual: int = int(str(counts.get("manual", 0)))
	var total: int = workshop + folder + manual
	return "All installed: %d mod%s (Workshop %d | Mods folder %d | Manual %d)%s" % [
		total, "" if total == 1 else "s", workshop, folder, manual, " - Working..." if busy else ""]

## The service's profile status in player words (#98): `ok` -> "ready", `missing` -> "mod missing", ...
static func status_words(status: String) -> String:
	return str(PROFILE_STATUS.get(status, status.replace("_", " ")))
func _render_profiles() -> void:
	_profiles.clear()
	_picker.clear()
	var selected_id: String = str(model.selected.get("id", ""))
	for profile: Dictionary in model.profiles:
		var status: String = status_words(str(profile.get("status", "unknown")))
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
		_arguments.text = model.names.launch_arguments(selected_id)
		var launch: Dictionary = ManagerModel.object(model.selected.get("launch"))
		_use_my_fps.set_pressed_no_signal(launch.get("frame_rate_limit") == null)
		_no_fog.set_pressed_no_signal(LaunchFlags.enabled(launch, "no_fog"))
		_skip_intros.set_pressed_no_signal(LaunchFlags.enabled(launch, "skip_intros"))
		_render.select(launch)
		_game_files.select(launch)
		if launch.get("frame_rate_limit") != null:
			_fps.value = float(str(launch.get("frame_rate_limit")))
func _update_thread_warning() -> void:
	_thread_warning.visible = processor_count < 8 and model.names.thread_warning_enabled()
func _launch_locked() -> bool:
	return model.busy or model.selected_locked() or model.selected.is_empty()
func _menu_chosen(key: String) -> void:
	match key:
		TopMenus.NEW_PROFILE: _guard(func() -> void: _edit("New"))
		TopMenus.NEW_COPY: _guard(func() -> void: _edit("Copy"))
		TopMenus.RENAME: _guard(func() -> void: _edit("Rename"))
		TopMenus.DELETE: _guard(_confirm_delete)
		TopMenus.IMPORT_LIST: _order.extras.open_exchange(true)
		TopMenus.EXPORT_LIST: _order.extras.open_exchange(false)
		TopMenus.BROWSE_WORKSHOP: _browse_workshop()
func _browse_workshop() -> void:
	var error: int = shell_open.call("steam://url/SteamWorkshopPage/32470")
	if error != OK:
		model.show_error("Steam could not open the EaW Workshop (%s)." % error)
func _edit(action: String) -> void:
	_dialog_action = action
	_dialog.title = action + " profile"
	_name.text = "" if action == "New" else str(model.selected.get("name", "")) + (" copy" if action == "Copy" else "")
	_dialog_suggestions = model.suggestions()
	_leaf.visible = action == "New" and not _dialog_suggestions.is_empty()
	_leaf.clear()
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
			var item: Dictionary = {"leaf": ""} # no suggestion on this PC: an empty profile
			if _leaf.selected >= 0 and _leaf.selected < _dialog_suggestions.size():
				item = _dialog_suggestions[_leaf.selected].duplicate()
			item["name"] = name_text
			model.create([item])
		"Copy": model.copy_profile(name_text)
		"Rename": model.rename_profile(name_text)

func _save_launch(play: bool) -> void:
	model.save_launch(int(_fps.value), play, _use_my_fps.button_pressed, _no_fog.button_pressed, _skip_intros.button_pressed, _render.value(), _game_files.value(), _arguments.text)
func _focus_order() -> void:
	var controls: Array[Control] = []
	var names: Array[String] = ["ClearStaleState", "ProfilePicker", "ProfileMenu", "WorkshopMenu", "Refresh", "AdvancedMode", "WarningDetails", "NewProfile", "FirstName", "Create", "CancelName", "PicksName", "AddFromSteam", "AddFromZip", "GuideAddFolder", "CreateFromPicks", "GuideRetry", "GuideReview", "GuidePlay", "Profiles", "Layers", "RenameLayer", "ResetLayerName", "OpenWorkshop", "AddMenu",
		"AddLayerChoice", "AddLayer", "SeparatorLabel", "AddSeparator", "RemoveSeparator", "SaveOrder", "RevertOrder", "AcceptOrderWarnings", "Details", "LayerDetails", "UseMyFPS", "FPS", "NoFog", "SkipIntros", "RenderDriver", "GameFiles", "GameFilesShow", "LaunchArguments", "SaveLaunch", "CheckBeforePlay", "ThreadWarningOption", "SteamNames", "RefreshSteamNames", "Play"]
	if (%AddPopup as PopupPanel).visible:
		names = ["AddLayerChoice", "AddLayer", "SeparatorLabel", "AddSeparator", "RemoveSeparator", "AddFolder", "ManualFolderChoice", "ForgetFolder"]
	for control_name: String in names:
		if control_name == "Create":
			controls.append_array(first_run_card.focus_controls())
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
	controls.assign(controls.filter(func(c: Control) -> bool: return c.get_window() == get_window())) # popped-out tabs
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

## Runs `action` now, or after the Save / Discard question when the order has unsaved edits.
func guard(action: Callable) -> void:
	_guard(action)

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
	ManagerBanner.copy(model, _banner, _game)

func _render_banner() -> void:
	ManagerBanner.render(model, _banner, _unchecked, _button("CopyBanner"), _button("ClearStaleState"))
	_unchecked_profile = {} if not model.download_note().is_empty() else _unchecked_profile

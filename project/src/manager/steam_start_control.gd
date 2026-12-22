class_name SteamStartControl
extends Node
## The "Start EAWR from Steam" tick: off by default, hidden unless this Windows kit and this Steam install allow it.
## Turning it on asks first (it replaces a file Steam installed). When Steam has undone it, the player is asked once
## whether to set it up again.

var _box: CheckBox = null
var _confirm: ConfirmationDialog = null
var _redo: ConfirmationDialog = null
var _model: ManagerModel = null
var _steam: SteamStart = SteamStart.new()
var _state: SteamStart.State = SteamStart.State.UNAVAILABLE
var _options: SteamOptions = null


static func attach(screen: Control, model: ManagerModel) -> SteamStartControl:
	var control: SteamStartControl = SteamStartControl.new()
	screen.add_child(control)
	var arguments: Dictionary = LauncherArguments.from_command_line()
	control._options = SteamOptions.new(model, str(arguments.get(SteamOptions.ARGUMENT, "")))
	var service: String = str(arguments.get("--eawr-mods-service", ""))
	control.bind(screen.get_node("%SteamStart") as CheckBox, screen.get_node("%SteamStartConfirm") as ConfirmationDialog,
		screen.get_node("%SteamStartRedo") as ConfirmationDialog, model,
		service.get_base_dir() if OS.get_name() == "Windows" else "")
	return control


func bind(box: CheckBox, confirm: ConfirmationDialog, redo: ConfirmationDialog, model: ManagerModel,
		kit: String) -> void:
	_box = box
	_confirm = confirm
	_redo = redo
	_model = model
	_steam.kit = kit
	_box.visible = false
	_box.toggled.connect(_toggled)
	_confirm.confirmed.connect(func() -> void: _apply(_steam.turn_on()))
	_confirm.canceled.connect(_show_state)
	_redo.confirmed.connect(func() -> void: _apply(_steam.turn_on()))
	# Leaving it off removes our copy of the old original, so the question is not asked again.
	_redo.canceled.connect(func() -> void: _apply(_steam.turn_off()))
	_model.changed.connect(_model_changed)
	_model_changed()


## Steam changes the files behind our back, so look again when the player comes back to the window.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and _box != null and not _steam.kit.is_empty():
		refresh()


## Reads the files again: keeps an installed stand-in current, shows the tick and asks about an undone setup.
func refresh() -> void:
	var failure: String = _steam.refresh()
	if not failure.is_empty():
		_model.show_error(failure)
	_state = _steam.state()
	_show_state()
	if _state == SteamStart.State.UNDONE and _box.visible and not _redo.visible and not _confirm.visible:
		_redo.popup_centered()
		DialogCentre.keep_centred(_redo)


func _model_changed() -> void:
	var root: String = _model.game_root() if not _steam.kit.is_empty() else ""
	if root != _steam.game:
		_steam.game = root
		refresh()
	else:
		_show_state()


func _show_state() -> void:
	_box.visible = _state != SteamStart.State.UNAVAILABLE and not _model.first_run
	_box.set_pressed_no_signal(_state == SteamStart.State.ON or _state == SteamStart.State.NO_ORIGINAL)


func _toggled(pressed: bool) -> void:
	if not pressed:
		_apply(_steam.turn_off())
		return
	_confirm.popup_centered()
	DialogCentre.keep_centred(_confirm)


func _apply(failure: String) -> void:
	_state = _steam.state()
	_show_state()
	if not failure.is_empty():
		_model.show_error(failure)

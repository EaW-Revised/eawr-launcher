class_name UpdateStrip
extends PanelContainer
## The always-visible update strip under the header. It cannot be dismissed: it shows an update, the download, a
## failure with Retry, or (automatic checks off) the last known result with Check now. What it says comes from
## UpdateStripModel; this node only draws it and forwards the buttons to the updates panel.

signal notes_requested

var _panel: UpdatesPanel = null
var _label: RichTextLabel = RichTextLabel.new()
var _bar: ProgressBar = ProgressBar.new()
var _buttons: Dictionary = {}


func bind(panel: UpdatesPanel) -> void:
	_panel = panel
	name = "UpdateStrip"
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	add_child(row)
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.fit_content = true
	_label.scroll_active = false
	_label.bbcode_enabled = true
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_color_override("default_color", StripStyle.TEXT)
	row.add_child(_label)
	_bar.custom_minimum_size = Vector2(160, 14)
	_bar.show_percentage = false
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_bar)
	# Row order as v7 `off`: Check now, Update now, What is new.
	var handlers: Dictionary = {
		UpdateStripModel.ACTION_CHECK: panel.check_now, UpdateStripModel.ACTION_UPDATE: panel.update_now,
		UpdateStripModel.ACTION_NOTES: _on_notes, UpdateStripModel.ACTION_RETRY: panel.retry,
		UpdateStripModel.ACTION_CANCEL: panel.cancel_download, UpdateStripModel.ACTION_BACK: panel.update_now,
	}
	for action: String in handlers:
		var button: Button = Button.new()
		button.name = action.capitalize() + "Button"
		button.text = str(UpdateStripModel.LABELS[action])
		if action == UpdateStripModel.ACTION_UPDATE:
			button.text = UpdatePageFlow.button_text(panel.client, button.text)
		button.focus_mode = Control.FOCUS_ALL
		StripStyle.style_button(button, is_primary(action))
		var handler: Callable = handlers[action]
		button.pressed.connect(handler)
		row.add_child(button)
		_buttons[action] = button
	panel.state_changed.connect(render)
	render()


func render() -> void:
	var state: Dictionary = UpdateStripSnapshot.strip(_panel)
	visible = state["visible"] == true
	add_theme_stylebox_override("panel", StripStyle.background(str(state["kind"])))
	var message: String = str(state["text"]).replace("[", "[lb]")
	if state["kind"] == UpdateStripModel.KIND_AVAILABLE or state["kind"] == UpdateStripModel.KIND_OFF:
		var version: String = str(state.get("version", "")).replace("[", "[lb]")
		if not version.is_empty():
			message = message.replace("Update available: " + version, "[b]Update available: " + version + "[/b]")
	_label.text = message
	var progress: float = UpdateData.number(state["progress"])
	_bar.visible = state["kind"] == UpdateStripModel.KIND_DOWNLOADING and progress >= 0.0
	_bar.value = progress * 100.0
	var actions: Array = UpdateData.list(state["actions"])
	for action: String in _buttons:
		var button: Button = _buttons[action]
		button.visible = actions.has(action)
		button.disabled = _panel.phase != "idle" and action != UpdateStripModel.ACTION_CANCEL


## The light (primary) buttons, as v7: Update now (or Go back to stable) and Retry. Check now, What is new and
## Cancel are the normal ones.
static func is_primary(action: String) -> bool:
	return action == UpdateStripModel.ACTION_UPDATE or action == UpdateStripModel.ACTION_RETRY \
		or action == UpdateStripModel.ACTION_BACK


## What is new. With checks off and no update loaded yet, it first runs the one manual check that fetches the notes
## and opens Preferences only when that check is over (the strip says "Checking" meanwhile); a failed check leaves its line
## where the notes go.
func _on_notes() -> void:
	if _panel.client.manifest.is_empty() and not _panel.client.settings.enabled():
		await _panel.check_and_wait()
	notes_requested.emit()

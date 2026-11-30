extends Node
## Synthetic pictures of the first-run card (step 1: New profile…, the name step, tick rows, the inline message) and the
## four states (normal / hover / pressed / disabled) of its controls, 1200x800.
##   godot --path project --resolution 1200x800 res://tests/capture_firstrun.tscn -- --out=<folder>
## Needs a real renderer (not --headless) and EAWR_CAPTURE_SANDBOX=1 with an isolated user-data folder.

const SHEET_FILL: Color = Color("2e2e2e")

var _out: String = ""
var _main: Control = null
var _manager: ManagerScreen = null


func _ready() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
	_capture.call_deferred()


func _capture() -> void:
	if _out.is_empty() or DisplayServer.get_name() == "headless" or OS.get_environment("EAWR_CAPTURE_SANDBOX") != "1":
		print("CAPTURE-REFUSED needs --out=<folder>, a renderer and EAWR_CAPTURE_SANDBOX=1")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	_main = (load("res://main.tscn") as PackedScene).instantiate() as Control
	get_tree().root.add_child(_main)
	get_tree().root.size = Vector2i(1200, 800)
	_manager = _main.get_node("%Manager") as ManagerScreen
	_prepare(0)
	await _frames()
	_hide_dialogs()
	await _save("firstrun-1-card")
	(_manager.get_node("%NewProfile") as Button).pressed.emit()
	await _frames()
	await _save("firstrun-2-name-step")
	var field: LineEdit = _manager.get_node("%FirstName") as LineEdit
	field.text = ""
	field.text_changed.emit("")
	(_manager.get_node("%Create") as Button).pressed.emit()
	await _frames()
	await _save("firstrun-3-empty-name-message")
	_prepare(3)
	(_manager.get_node("%NewProfile") as Button).pressed.emit()
	await _frames()
	await _save("firstrun-4-several-suggestions")
	var rows: VBoxContainer = _manager.get_node("%Suggested") as VBoxContainer
	(rows.get_child(0) as CheckBox).button_pressed = true
	(rows.get_child(1) as CheckBox).button_pressed = true
	await _frames()
	await _save("firstrun-5-two-ticked")
	_prepare(8)
	(_manager.get_node("%NewProfile") as Button).pressed.emit()
	await _frames()
	await _save("firstrun-6-eight-suggestions-scroll")
	_prepare(0)
	(_manager.get_node("%Create") as Button).pressed.emit()
	_sheet()
	await _frames()
	await _save("firstrun-controls-states")
	get_tree().quit(0)


## The card with `count` suggestions (playable mods) and the built-in Unmodded FoC in the picker.
func _prepare(count: int) -> void:
	var model: ManagerModel = _manager.model
	model.client.state = ModsServiceClient.State.READY
	model.game = {"root": "<synthetic>/game", "kind": "synthetic"}
	model.game_checked = true
	model.discovery_complete = true
	model.loaded = true
	model.records.clear()
	for index: int in count:
		model.records.append({"key": "workshop:%d" % (1000 + index), "name": "Example mod %d" % (index + 1), "root": "<synthetic>/Demo%d" % index,
			"kind": "workshop", "role": "playable", "state": "installed", "version": "1.0", "parents": [], "modinfo": {}})
	model.profiles = []
	model.put_builtin_first()
	model.selected = {}
	model.first_run = true
	_manager.render()
	model.changed.emit()
	var card: FirstRunCard = _manager.first_run_card
	if card.name_step_open():
		card.close_name_step()


## Every new control of the card in its four states, on one sheet.
func _sheet() -> void:
	var sheet: ColorRect = ColorRect.new()
	sheet.color = SHEET_FILL
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_tree().root.add_child(sheet)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.position = Vector2(24, 16)
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 14)
	sheet.add_child(grid)
	for heading: String in ["Control", "Normal", "Hover", "Pressed (field: focused)", "Disabled"]:
		_cell(grid, _label(heading))
	var states: Array[String] = ["normal", "hover", "pressed", "disabled"]
	_cell(grid, _label("Name field"))
	for state: String in states:
		var field: LineEdit = (_manager.get_node("%FirstName") as LineEdit).duplicate(0) as LineEdit
		field.text = "My first profile"
		field.custom_minimum_size = Vector2(190, 0)
		field.editable = state != "disabled"
		if state == "pressed":
			field.add_theme_stylebox_override("normal", field.get_theme_stylebox("focus"))
		_cell(grid, field)
	for spec: Array in [["Create profile (primary)", "%Create"], ["New profile…", "%NewProfile"], ["Cancel", "%CancelName"]]:
		_cell(grid, _label(str(spec[0])))
		for state: String in states:
			var button: Button = (_manager.get_node(str(spec[1])) as Button).duplicate(0) as Button
			button.show()
			button.disabled = state == "disabled"
			_as_state(button, state)
			_cell(grid, button)
	_cell(grid, _label("Tick row"))
	for state: String in states:
		var box: CheckBox = CheckBox.new()
		box.text = "Example mod 1"
		box.disabled = state == "disabled"
		box.button_pressed = state == "pressed"
		if state == "hover":
			box.add_theme_stylebox_override("normal", box.get_theme_stylebox("hover"))
		_cell(grid, box)
	_cell(grid, _label("Skip link"))
	for state: String in states:
		var link: LinkButton = (_manager.get_node("%Skip") as LinkButton).duplicate(0) as LinkButton
		link.disabled = state == "disabled"
		if state != "normal" and state != "disabled":
			link.add_theme_color_override("font_color", link.get_theme_color("font_hover_color" if state == "hover" else "font_pressed_color"))
		_cell(grid, link)


## A still picture cannot hold a mouse: hover and pressed copies wear the style the button really uses for that state.
func _as_state(button: Button, state: String) -> void:
	if state == "hover" or state == "pressed":
		button.add_theme_stylebox_override("normal", button.get_theme_stylebox(state))
		button.add_theme_color_override("font_color", button.get_theme_color("font_%s_color" % state))


func _cell(grid: GridContainer, control: Control) -> void:
	grid.add_child(control)


func _label(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	return label


func _hide_dialogs() -> void:
	for node: Node in _main.find_children("*", "Window", true, false):
		if not (node is PopupMenu):
			(node as Window).hide()


func _frames() -> void:
	for frame: int in 6:
		await get_tree().process_frame


func _save(name: String) -> void:
	await _frames()
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("CAPTURE-PNG ", name, " ", error)

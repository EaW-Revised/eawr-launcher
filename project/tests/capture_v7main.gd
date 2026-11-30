extends Node
## Offline, synthetic pictures of the main window against mock-up v7: the Running strip, the Unsaved line, All installed.
##   godot --path project --resolution 1200x800 res://tests/capture_v7main.tscn -- --out=<folder>
## Needs a real renderer. Refuses to run unless EAWR_CAPTURE_SANDBOX=1 (it writes a status file into user://).

var _out: String = ""
var _main: Control = null
var _manager: ManagerScreen = null


func _ready() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
	_capture.call_deferred()


func _capture() -> void:
	if _out.is_empty() or DisplayServer.get_name() == "headless":
		print("CAPTURE-NEEDS --out=<folder> and a renderer")
		get_tree().quit(2)
		return
	if OS.get_environment("EAWR_CAPTURE_SANDBOX") != "1":
		print("CAPTURE-REFUSED set EAWR_CAPTURE_SANDBOX=1 and use an isolated user-data folder (APPDATA)")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	_main = (load("res://main.tscn") as PackedScene).instantiate() as Control
	get_tree().root.add_child(_main)
	get_tree().root.size = Vector2i(1200, 800)
	_manager = _main.get_node("%Manager") as ManagerScreen
	_fill()
	var status_path: String = "user://capture-v7-watchdog.json"
	var watchdog: SessionWatchdog = SessionWatchdog.new({"--eawr-watchdog": status_path, "--eawr-watchdog-token": "cap"})
	var panel: RunningPanel = RunningPanel.new()
	panel.name = "RunningPanel"
	_manager.add_child(panel)
	panel.bind(_manager.model, watchdog)
	var clean: Button = Button.new()
	clean.name = "CleanInstances"
	clean.text = "Clean instance folders"
	if panel.has_method("add_secondary"):
		panel.call("add_secondary", clean)
	else:
		panel.add_child(clean)
	_write_status(status_path, false)
	panel.render()
	await _save("01-main-idle")
	_write_status(status_path, true)
	panel.render()
	await _save("02-main-hung-window")
	_write_status(status_path, false)
	var instances: InstanceState = InstanceState.new("user://capture-v7-instances")
	instances.rows = [{"id": 1, "profile": "synthetic", "pid": 4242, "started": Time.get_unix_time_from_system() - 75.0, "verified": true}]
	_manager.model.instances = instances
	panel.render()
	await _save("03-main-game-running")
	_manager.model.instances = null
	panel.render()
	var editor: LoadOrderEditor = _manager.get_node("%LoadOrder") as LoadOrderEditor
	editor.render()
	editor.dirty = true
	editor.render()
	var note: Label = _manager.get_node("%OrderNote") as Label
	print("CAPTURE-NOTE text=", note.text, " visible=", note.is_visible_in_tree(), " rect=", note.get_global_rect(), " tooltip=", note.tooltip_text)
	await _save("04-main-unsaved-order")
	editor.dirty = false
	editor.render()
	await _sheet(panel)
	DirAccess.remove_absolute(status_path)
	get_tree().quit(0)


func _write_status(path: String, hung: bool) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": 1, "token": "cap", "hung": hung}))
	file.close()


## Real copies of the strip's two buttons in the four states (hover and pressed wear their own theme style).
func _sheet(panel: RunningPanel) -> void:
	var sheet: ColorRect = ColorRect.new()
	sheet.color = Color("2e2e2e")
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_tree().root.add_child(sheet)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.position = Vector2(24, 12)
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 8)
	sheet.add_child(grid)
	for heading: String in ["Control", "Normal", "Hover", "Pressed", "Disabled"]:
		var label: Label = Label.new()
		label.text = heading
		grid.add_child(label)
	var source: Array[Button] = [panel.force_button, panel.find_child("CleanInstances", true, false) as Button]
	for button: Button in source:
		var caption: Label = Label.new()
		caption.text = button.text
		grid.add_child(caption)
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			var copy: Button = button.duplicate(0) as Button
			copy.disabled = state == "disabled"
			grid.add_child(copy)
			if state == "hover" or state == "pressed":
				copy.add_theme_stylebox_override("normal", copy.get_theme_stylebox(state))
				copy.add_theme_color_override("font_color", copy.get_theme_color("font_%s_color" % state))
	await _save("05-strip-button-states")


func _fill() -> void:
	var model: ManagerModel = _manager.model
	model.client.state = ModsServiceClient.State.READY
	model.game = {"root": "<synthetic>/game", "kind": "synthetic"}
	model.game_checked = true
	model.discovery_complete = true
	model.loaded = true
	model.first_run = false
	model.records.clear()
	var names: Array[String] = ["Empire at War: Remake 4.0", "Remake 4.0 FFT patch", "Thrawns Revenge 3.1"]
	var keys: Array[String] = ["mods:Remake40", "mods:Fft", "mods:Thrawn"]
	var layers: Array[Dictionary] = []
	for index: int in 3:
		model.records.append({"key": keys[index], "name": names[index], "root": "<synthetic>/Demo%s" % index, "kind": "mods-folder",
			"state": "installed", "version": "1.0", "why": "player", "parents": [], "modinfo": {"name": names[index]}})
		layers.append({"key": keys[index], "root": "<synthetic>/Demo%s" % index})
	model.layer_rows = model.records.duplicate(true)
	model.selected_status = "ok"
	model.selected_launchable = true
	model.selected = {"id": "synthetic", "name": "Synthetic profile", "layers": layers, "order_source": "manual",
		"separators": [], "launch": {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": null}}
	model.profiles = [{"id": "synthetic", "name": "Synthetic profile", "status": "ok"}]
	_manager.render()
	for window: Node in _main.find_children("*", "Window", true, false):
		if not (window is PopupMenu):
			(window as Window).hide()


func _save(name: String) -> void:
	for frame: int in 8:
		await get_tree().process_frame
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("CAPTURE-PNG ", name, " ", error)

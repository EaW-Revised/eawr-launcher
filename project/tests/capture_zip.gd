extends Node
## Offline, synthetic pictures of Add from zip at 1200x800: the bar button, the result line, the name clash prompt,
## the "not a mod" line and a sheet with every new button in its normal, hover, pressed and disabled look.
##   godot --path project --resolution 1200x800 res://tests/capture_zip.tscn -- --out=<folder>
## Needs a real renderer (not --headless). Writes <folder>/zip-*.png. The zips and the game folder are made under user://.

var _out: String = ""
var _main: Control = null
var _base: String = ""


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
	DirAccess.make_dir_recursive_absolute(_out)
	_base = ProjectSettings.globalize_path("user://zip-capture")
	UpdateStore.remove_tree(_base)
	DirAccess.make_dir_recursive_absolute(_base.path_join("game/corruption/Mods/RaW/Data"))
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate() as Control
	_main = main
	get_tree().root.add_child(main)
	get_tree().root.size = Vector2i(1200, 800)
	var manager: ManagerScreen = main.get_node("%Manager") as ManagerScreen
	_fill_manager(manager)
	var controller: ZipImportController = manager.get_node("ZipImport") as ZipImportController
	controller.order.dirty = true
	await _frames()
	print("CAPTURE-READY")
	_hide_dialogs()
	await _shot("zip-1-bar")
	var nested: String = JSON.stringify({"name": "Thrawns Revenge 3.1"})
	ZipFixture.write(_base.path_join("trs.zip"), [{"name": "ThrawnsRevenge31/modinfo.json", "data": nested},
		{"name": "ThrawnsRevenge31/Data/XML/a.xml", "data": "x"}])
	controller.open_zip(_base.path_join("trs.zip"))
	_hide_dialogs()
	await _shot("zip-2-result")
	ZipFixture.write(_base.path_join("RaW.zip"), [{"name": "Data/XML/a.xml", "data": "x"}])
	controller.open_zip(_base.path_join("RaW.zip"))
	await _shot("zip-3-clash")
	controller.clash_dialog.hide()
	ZipFixture.write(_base.path_join("broken.zip"), [{"name": "readme.txt", "data": "x"}])
	controller.open_zip(_base.path_join("broken.zip"))
	await _shot("zip-4-not-a-mod")
	await _sheet(controller)
	UpdateStore.remove_tree(_base)
	get_tree().quit(0)


func _fill_manager(manager: ManagerScreen) -> void:
	var model: ManagerModel = manager.model
	model.client.state = ModsServiceClient.State.READY
	model.game = {"root": _base.path_join("game"), "kind": "synthetic"}
	model.game_checked = true
	model.discovery_complete = true
	model.loaded = true
	model.selected_status = "ok"
	model.selected_launchable = true
	var layers: Array[Dictionary] = []
	for index: int in 3:
		var key: String = "mods:Demo%s" % index
		var name: String = ["Empire at War: Remake 4.0", "Remake 4.0 FFT patch", "Thrawns Revenge 3.1"][index]
		model.records.append({"key": key, "name": name, "root": "<synthetic>/Demo%s" % index, "kind": "mods-folder",
			"state": "installed", "version": "1.0", "why": "player", "parents": [], "modinfo": {"name": name}})
		layers.append({"key": key, "root": "<synthetic>/Demo%s" % index})
	model.layer_rows = model.records.duplicate(true)
	model.selected = {"id": "synthetic", "name": "Remake 4.0 + FFT - Patched", "layers": layers, "order_source": "player",
		"separators": [], "launch": {"mode": "front-end", "render_thread": "safe", "frame_rate_limit": null}}
	model.profiles = [{"id": "synthetic", "name": "Remake 4.0 + FFT - Patched", "status": "ok"}]
	manager.render()


func _hide_dialogs() -> void:
	for node: Node in _main.find_children("*", "Window", true, false):
		(node as Window).hide()


func _frames() -> void:
	for frame: int in 6:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await _frames()
	await _save(name)


func _save(name: String) -> void:
	# The launcher sleeps between frames when idle, so draw on demand instead of waiting for the next frame.
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("CAPTURE-PNG ", name, " ", error)


## Each new button four times. The hover and pressed copies show the style the button really uses for that state,
## because a still picture cannot hold a mouse.
func _sheet(controller: ZipImportController) -> void:
	_hide_dialogs()
	var sheet: Control = ColorRect.new()
	(sheet as ColorRect).color = Color("2e2e2e")
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_tree().root.add_child(sheet)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.position = Vector2(24, 24)
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 14)
	sheet.add_child(grid)
	for heading: String in ["Button", "Normal", "Hover", "Pressed", "Disabled"]:
		var label: Label = Label.new()
		label.text = heading
		grid.add_child(label)
	var rows: Array[Array] = [["Workshop menu: Add from zip…", "Add from zip…", false], ["Add to this profile", controller.add_button.text, false],
		["Show folder", controller.folder_button.text, false], ["Prompt: Cancel", "Cancel", false], ["Prompt: Keep both", "Keep both", false],
		["Prompt: Replace", "Replace", true]]
	for row: Array in rows:
		var red: bool = row[2]
		var caption: Label = Label.new()
		caption.text = str(row[0])
		grid.add_child(caption)
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			var button: Button = Button.new()
			button.text = str(row[1])
			if red:
				button.add_theme_color_override("font_color", Color(1.0, 0.55, 0.55))
			button.disabled = state == "disabled"
			grid.add_child(button)
			if state == "hover" or state == "pressed":
				button.add_theme_stylebox_override("normal", button.get_theme_stylebox(state))
				if not red:
					button.add_theme_color_override("font_color", button.get_theme_color("font_" + state + "_color"))
	await _frames()
	await _save("zip-5-button-states")

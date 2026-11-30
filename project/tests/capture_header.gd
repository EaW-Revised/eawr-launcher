extends Node
## Offline, synthetic pictures of the header, the four update strip states and the About panel at 1200x800, plus a
## sheet that shows every new button in its normal, hover, pressed and disabled look.
##   godot --path project --resolution 1200x800 res://tests/capture_header.tscn -- --out=<folder>
## Needs a real renderer (not --headless). Writes <folder>/strip-*.png, about.png and button-states.png.

var _out: String = ""
var _main: Control = null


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
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate() as Control
	_main = main
	get_tree().root.add_child(main)
	get_tree().root.size = Vector2i(1200, 800)
	var manager: ManagerScreen = main.get_node("%Manager") as ManagerScreen
	_fill_manager(manager)
	var updates: UpdatesPanel = main.get("_updates")
	var header: HeaderController = main.get("_header")
	var client: UpdateClient = updates.client
	client.installed_version = "0.3.8"
	client.settings.set_enabled(true)
	var listing: String = JSON.stringify([{"tag_name": "v0.3.8", "published_at": "2026-11-27T10:00:00Z"}])
	DirAccess.make_dir_recursive_absolute(client.store.root)
	var file: FileAccess = FileAccess.open(client.store.root.path_join("listing.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(listing)
		file.close()
	client.settings.record_check(int(Time.get_unix_time_from_system()) - 3600, "")
	header.show_hello({"game_release": "0.3.8", "service_version": "0.3.8", "engine_build": "0.3.8+956f27101690+gcsync2",
		"protocol": {"major": 1, "minor": 14}})
	header.set_connection("ready", "")
	await _frames()
	print("CAPTURE-READY")
	client.manifest = {"version": "0.1.38"}
	await _shot(updates, "strip-1-available")
	updates.phase = "downloading"
	updates.progress = 0.42
	await _shot(updates, "strip-2-downloading")
	updates.phase = "idle"
	updates.progress = -1.0
	updates.failure = "Update failed: Could not reach the update server: connection timed out"
	await _shot(updates, "strip-3-failed")
	updates.failure = ""
	client.manifest = {}
	client.settings.set_enabled(false)
	await _shot(updates, "strip-4-checks-off")
	client.settings.set_enabled(true)
	client.manifest = {"version": "0.1.38"}
	updates._refresh()
	_hide_dialogs()
	updates.show_message("")
	header.open_about()
	await _frames()
	await _save("about")
	await _about_shots(main, updates, header, client)
	await _sheet(main)
	# The pictures are synthetic: leave no settings or release listing behind in the user-data folder.
	DirAccess.remove_absolute(UpdateSettings.SETTINGS_PATH)
	DirAccess.remove_absolute(client.store.root.path_join("listing.json"))
	get_tree().quit(0)


func _fill_manager(manager: ManagerScreen) -> void:
	var model: ManagerModel = manager.model
	model.client.state = ModsServiceClient.State.READY
	model.game = {"root": "<synthetic>/game", "kind": "synthetic"}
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


## Other dialogs of the synthetic screen (the Steam names note) would sit on top of the pictures.
func _hide_dialogs() -> void:
	for node: Node in _main.find_children("*", "Window", true, false):
		(node as Window).hide()


func _frames() -> void:
	for frame: int in 6:
		await get_tree().process_frame


func _shot(updates: UpdatesPanel, name: String) -> void:
	_hide_dialogs()
	updates.show_message("")
	updates._refresh()
	await _frames()
	await _save(name)


func _save(name: String) -> void:
	# The launcher sleeps between frames when idle, so draw on demand instead of waiting for the next frame.
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("CAPTURE-PNG ", name, " ", error)


## Every new button, four times: normal, hover, pressed, disabled. The hover and pressed copies show the style the
## button really uses for those states (read from the button's own theme), because a still picture cannot hold a mouse.
func _sheet(main: Control) -> void:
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
	var rows: Array[Array] = [["Update now", true, true], ["What is new", false, true], ["Check now", false, true],
		["Retry", true, true], ["Cancel", false, true], ["About", false, false]]
	for row: Array in rows:
		var strip_button: bool = row[2]
		var primary: bool = row[1]
		var caption: Label = Label.new()
		caption.text = str(row[0])
		grid.add_child(caption)
		for state: String in ["normal", "hover", "pressed", "disabled"]:
			var bar: PanelContainer = PanelContainer.new()
			bar.add_theme_stylebox_override("panel", StripStyle.background(UpdateStripModel.KIND_AVAILABLE if strip_button else ""))
			var button: Button = Button.new()
			button.text = str(row[0])
			if strip_button:
				StripStyle.style_button(button, primary)
			button.disabled = state == "disabled"
			bar.add_child(button)
			grid.add_child(bar)
			if state == "hover" or state == "pressed":
				var look: StyleBox = button.get_theme_stylebox(state)
				button.add_theme_stylebox_override("normal", look)
				for colour: String in ["font_color"]:
					button.add_theme_color_override(colour, button.get_theme_color("font_" + state + "_color"))
	await _frames()
	await _save("button-states")


## The header with no badge on About, in four update states, and the About button in its four looks; the About panel
## with the Remove leftover game folders button; the list header without the Filter mods field. Header pictures are
## the top of the window, so they are cropped to the header and the strip.
func _about_shots(main: Control, updates: UpdatesPanel, header: HeaderController, client: UpdateClient) -> void:
	var about_panel: AboutPanel = header.about_panel()
	about_panel.hide()
	var about_button: Button = main.get_node("%AboutButton") as Button
	var states: Array[Array] = [["1-update-available", "available"], ["2-up-to-date", "current"], ["3-check-error", "error"], ["4-checking", "checking"]]
	for entry: Array in states:
		updates.failure = ""
		updates.phase = "idle"
		updates.progress = -1.0
		client.manifest = {"version": "0.1.38"} if entry[1] == "available" else {}
		if entry[1] == "error":
			updates.failure = "Update check failed: could not reach the update server"
		if entry[1] == "checking":
			updates.phase = "checking"
		_hide_dialogs()
		updates.show_message("")
		updates._refresh()
		header.refresh()
		await _frames()
		await _crop("header-%s" % entry[0], Rect2i(0, 0, 1200, 150))
	updates.failure = ""
	updates.phase = "idle"
	client.manifest = {"version": "0.1.38"}
	updates._refresh()
	header.refresh()
	await _frames()
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		about_button.disabled = state == "disabled"
		for name: String in ["normal", "hover", "pressed", "disabled"]:
			about_button.remove_theme_stylebox_override(name)
		if state == "hover" or state == "pressed":
			about_button.add_theme_stylebox_override("normal", about_button.get_theme_stylebox(state))
			about_button.add_theme_color_override("font_color", about_button.get_theme_color("font_" + state + "_color"))
		else:
			about_button.remove_theme_color_override("font_color")
		await _frames()
		await _crop("about-button-%s" % state, Rect2i(840, 0, 360, 110))
	about_button.disabled = false
	for name: String in ["normal", "hover", "pressed", "disabled"]:
		about_button.remove_theme_stylebox_override(name)
	about_button.remove_theme_color_override("font_color")
	await _frames()
	await _crop("list-header-no-filter", Rect2i(0, 150, 1200, 520))
	header.open_about()
	await _frames()
	var cleanup: Button = about_panel.find_child("RemoveLeftoverFolders", true, false) as Button
	# About opens at its own size; the button sits at the bottom, so scroll there the way a player would.
	var scrolls: Array[Node] = about_panel.find_children("*", "ScrollContainer", true, false)
	var scroll: ScrollContainer = scrolls[0] as ScrollContainer if not scrolls.is_empty() else null
	await _frames()
	if scroll != null:
		print("CAPTURE-ABOUT size=%s scroll_max=%s" % [str(about_panel.size), str(scroll.get_v_scroll_bar().max_value)])
		scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
	await _frames()
	await _save("about-with-leftover-folders")
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		cleanup.disabled = state == "disabled"
		for name: String in ["normal", "hover", "pressed", "disabled"]:
			cleanup.remove_theme_stylebox_override(name)
		if state == "hover" or state == "pressed":
			cleanup.add_theme_stylebox_override("normal", cleanup.get_theme_stylebox(state))
		await _frames()
		await _save("leftover-button-%s" % state)
	cleanup.disabled = false
	for name: String in ["normal", "hover", "pressed", "disabled"]:
		cleanup.remove_theme_stylebox_override(name)
	about_panel.hide()


func _crop(name: String, area: Rect2i) -> void:
	RenderingServer.force_draw()
	var image: Image = get_tree().root.get_texture().get_image()
	var error: Error = image.get_region(area).save_png(_out.path_join(name + ".png"))
	print("CAPTURE-PNG ", name, " ", error)

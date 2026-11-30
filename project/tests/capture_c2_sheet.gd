class_name CaptureC2Sheet
extends RefCounted
## The Add from zip / first-run button sheet for the C2 pictures, kept out of capture_menus.gd for the line cap.


static var _sheet: ColorRect = null


static func build(host: Node, manager: ManagerScreen, row: Callable) -> void:
	var real: Dictionary[String, Image] = {}
	for state: String in ["hover", "pressed"]:
		real[state] = await _real_state(host, (manager.get_node("ZipImport") as ZipImportController).path_link, state)
	var sheet: ColorRect = ColorRect.new()
	_sheet = sheet
	sheet.color = Color("2e2e2e")
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.get_tree().root.add_child(sheet)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.position = Vector2(24, 24)
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 12)
	sheet.add_child(grid)
	for title: String in ["Control", "Normal", "Hover", "Pressed", "Disabled"]:
		var heading: Label = Label.new()
		heading.text = title
		grid.add_child(heading)
	for spec: Array in [["New profile", "%Skip"], ["Create suggested", "%Create"]]:
		var path: String = str(spec[1])
		row.call(grid, str(spec[0]), func() -> Button: return (manager.get_node(path) as Button).duplicate(0) as Button)
	var label: Label = Label.new()
	label.text = "Zip folder link"
	grid.add_child(label)
	var original: LinkButton = (manager.get_node("ZipImport") as ZipImportController).path_link
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var link: LinkButton = original.duplicate(0) as LinkButton
		link.text = String.chr(92).join(["…", "Corruption", "Mods", "Example"])
		link.disabled = state == "disabled"
		if real.has(state):
			var picture: TextureRect = TextureRect.new()
			picture.texture = ImageTexture.create_from_image(real[state])
			grid.add_child(picture)
			link.free()
			continue
		grid.add_child(link)


## The link under a real (injected) mouse: hovered, or pressed and held. Returns a crop of what the renderer drew.
static func _real_state(host: Node, original: LinkButton, state: String) -> Image:
	var sheet: ColorRect = ColorRect.new()
	sheet.color = Color("2e2e2e")
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.get_tree().root.add_child(sheet)
	var link: LinkButton = original.duplicate(0) as LinkButton
	link.text = String.chr(92).join(["…", "Corruption", "Mods", "Example"])
	link.position = Vector2(40, 40)
	sheet.add_child(link)
	await _frames(host)
	var where: Vector2 = link.global_position + link.size / 2.0
	var move: InputEventMouseMotion = InputEventMouseMotion.new()
	move.position = where
	move.global_position = where
	Input.parse_input_event(move)
	await _frames(host)
	if state == "pressed":
		var down: InputEventMouseButton = InputEventMouseButton.new()
		down.button_index = MOUSE_BUTTON_LEFT
		down.pressed = true
		down.position = where
		down.global_position = where
		down.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(down)
		await _frames(host)
	RenderingServer.force_draw()
	var rect: Rect2i = Rect2i(Vector2i(link.global_position) - Vector2i(6, 6), Vector2i(link.size) + Vector2i(12, 12))
	var picture: Image = host.get_tree().root.get_texture().get_image().get_region(rect)
	print("CAPTURE-LINK ", state, " draw_mode=", link.get_draw_mode(), " ", link.get_theme_color("font_%s_color" % state))
	var away: InputEventMouseMotion = InputEventMouseMotion.new()
	away.position = Vector2(900, 700)
	away.global_position = away.position
	Input.parse_input_event(away)  # leave first, so the release is not a click
	var up: InputEventMouseButton = InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = away.position
	Input.parse_input_event(up)
	await _frames(host)
	sheet.free()
	return picture


## The zip result line for a 120+ character mod name, as the real window draws it.
static func long_name(host: Node, manager: ManagerScreen, save: Callable) -> void:
	if _sheet != null:
		_sheet.free()
		_sheet = null
	var zip: ZipImportController = manager.get_node("ZipImport") as ZipImportController
	var title: String = "Thrawn's Revenge Ultimate Edition Remastered Overhaul Pack (Balanced, Extended Campaign, Extra Factions, HD Textures) v3.1.4 final"
	zip._plan = {"title": title}
	zip._complete({"ok": true, "name": "ThrawnsRevengeUltimate", "path": "<synthetic>/Corruption/Mods/ThrawnsRevengeUltimate"})  # real folder names are capped at 80
	await _frames(host)
	await save.call("c2-long-name")
	zip.result_line.hide()


static func _frames(host: Node) -> void:
	for frame: int in 6:
		await host.get_tree().process_frame

class_name CaptureC2Sheet
extends RefCounted
## The Add from zip / first-run button sheet for the C2 pictures, kept out of capture_menus.gd for the line cap.


static func build(host: Node, manager: ManagerScreen, row: Callable) -> void:
	var sheet: ColorRect = ColorRect.new()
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
		grid.add_child(link)
		if state == "hover" or state == "pressed":
			link.add_theme_color_override("font_color", link.get_theme_color("font_%s_color" % state))

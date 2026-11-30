class_name PrimaryStyle
extends RefCounted
## The blue primary button of a dialog ("Add N mods", mock-up v7 --blue #4a86c5), drawn like the normal button with a
## blue fill. Hover is a little lighter, pressed a little darker, disabled the blue faded into the panel (40 %).
## A local override: the project theme belongs to the chrome section.

const FILL: Color = Color("4a86c5")
const HOVER: Color = Color("5a96d4")
const PRESSED: Color = Color("3a70a8")
const DISABLED: Color = Color("3e566f")


static func apply(button: Button) -> void:
	var fills: Dictionary = {"normal": FILL, "hover": HOVER, "pressed": PRESSED, "disabled": DISABLED}
	for state: String in fills:
		var base: StyleBox = button.get_theme_stylebox(state)
		var box: StyleBoxFlat = base.duplicate() as StyleBoxFlat if base is StyleBoxFlat else StyleBoxFlat.new()
		if not (base is StyleBoxFlat):
			box.set_corner_radius_all(4)
			box.set_content_margin_all(6.0)
		box.bg_color = fills[state]
		button.add_theme_stylebox_override(state, box)
	button.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.5))

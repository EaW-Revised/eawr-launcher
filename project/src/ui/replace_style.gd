class_name ReplaceStyle
extends RefCounted
## The destructive button of the name clash prompt, drawn as in mock-up v7: the normal button with a dark red fill
## (#8a3a3a) and the normal text colour. Hover is a little lighter, pressed a little darker, disabled greyed.

const FILL: Color = Color("8a3a3a")
const HOVER: Color = Color("a04646")
const PRESSED: Color = Color("6e2d2d")
const DISABLED: Color = Color("4a3a3a")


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

class_name StripStyle
extends RefCounted
## Colours and button looks of the update strip and the About button. Every button gets all four states
## (normal, hover, pressed, disabled) plus a focus ring, so none of them looks like a plain label.

const ORANGE: Color = Color("b8651b")
const BLUE: Color = Color("2f5f9e")
const RED: Color = Color("9c2f2f")
const GRAY: Color = Color("3a3a3a")
const BADGE: Color = Color("f0821e")
const TEXT: Color = Color("ffffff")


static func background(kind: String) -> StyleBoxFlat:
	var color: Color = GRAY
	match kind:
		UpdateStripModel.KIND_AVAILABLE:
			color = ORANGE
		UpdateStripModel.KIND_DOWNLOADING:
			color = BLUE
		UpdateStripModel.KIND_FAILED:
			color = RED
	return _box(color, Color(color, 0.0), 0)


## `primary`: a light button on the coloured strip. Otherwise an outlined, darker one.
static func style_button(button: Button, primary: bool) -> void:
	var states: Dictionary = {}
	if primary:
		states = {"normal": Color("ffffff"), "hover": Color("e4e4e4"), "pressed": Color("c4c4c4"), "disabled": Color(1, 1, 1, 0.35)}
		var dark: Color = Color("202020")
		for name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(name, dark)
		button.add_theme_color_override("font_disabled_color", Color(0.2, 0.2, 0.2, 0.7))
	else:
		states = {"normal": Color(0, 0, 0, 0.25), "hover": Color(0, 0, 0, 0.42), "pressed": Color(0, 0, 0, 0.6), "disabled": Color(0, 0, 0, 0.12)}
		for name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			button.add_theme_color_override(name, TEXT)
		button.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.45))
	for state: String in states:
		var fill: Color = states[state]
		button.add_theme_stylebox_override(state, _box(fill, Color(1, 1, 1, 0.14 if state == "disabled" else 0.7) if not primary else Color(0, 0, 0, 0.0), 1))
	var ring: StyleBoxFlat = _box(Color(0, 0, 0, 0), Color(1, 1, 1, 0.95), 2)
	button.add_theme_stylebox_override("focus", ring)


static func _box(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(4)
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 5
	box.content_margin_bottom = 5
	return box

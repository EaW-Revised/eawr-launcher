class_name PlayStyle
extends RefCounted
## The big green Play button. Four looks (normal, hover, pressed, disabled) plus a focus ring; it stays green
## in every state so it never reads as one of the plain grey buttons.

const NORMAL: Color = Color("3f8f56")
const HOVER: Color = Color("4fa868")
const PRESSED: Color = Color("2f7344")
const DISABLED: Color = Color("3a4a3f")
const EDGE: Color = Color("2a6a3c")
const EDGE_DISABLED: Color = Color("33423a")
const TEXT: Color = Color("ffffff")
const TEXT_DISABLED: Color = Color("8a9a8f")
const SIZE: Vector2 = Vector2(170, 52)
const FONT_SIZE: int = 22


static func apply(button: Button) -> void:
	button.custom_minimum_size = SIZE
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	for name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(name, TEXT)
	button.add_theme_color_override("font_disabled_color", TEXT_DISABLED)
	var fills: Dictionary = {"normal": NORMAL, "hover": HOVER, "pressed": PRESSED, "disabled": DISABLED}
	for state: String in fills:
		var fill: Color = fills[state]
		button.add_theme_stylebox_override(state, _box(fill, EDGE_DISABLED if state == "disabled" else EDGE, 1, state == "pressed"))
	button.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0), Color(1, 1, 1, 0.95), 2, false))


static func _box(fill: Color, edge: Color, width: int, pushed: bool) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(width)
	box.set_corner_radius_all(6)
	box.content_margin_left = 14.0
	box.content_margin_right = 14.0
	box.content_margin_top = 6.0
	box.content_margin_bottom = 6.0
	# A raised edge for the resting looks, pushed in (shifted down, darker) when pressed.
	if pushed:
		box.content_margin_top = 8.0
		box.content_margin_bottom = 4.0
	else:
		box.shadow_color = Color(0, 0, 0, 0.0) if fill.a == 0.0 else Color("1d4a2a")
		box.shadow_size = 0 if fill.a == 0.0 or fill == DISABLED else 2
		box.shadow_offset = Vector2(0, 2)
	return box

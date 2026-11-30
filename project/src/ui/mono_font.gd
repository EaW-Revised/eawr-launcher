class_name MonoFont
extends RefCounted
## The fixed-width face for v7's monospace blocks (Details body): the system's Consolas on Windows, a common
## monospace face elsewhere. Nothing is bundled; a missing face falls back through the list.

const NAMES: PackedStringArray = ["Consolas", "Cascadia Mono", "DejaVu Sans Mono", "Liberation Mono", "Courier New", "monospace"]
## v7's block text size.
const SIZE: int = 13

static var _font: SystemFont = null


static func font() -> SystemFont:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = NAMES
	return _font


## Gives a text box the fixed-width face at v7's size.
static func apply(control: Control) -> void:
	control.add_theme_font_override("font", font())
	control.add_theme_font_size_override("font_size", SIZE)

class_name MonoFont
extends RefCounted
## The fixed-width face for v7's monospace blocks (Details body): the system's Consolas on Windows, a common
## monospace face elsewhere. Nothing is bundled; a missing face falls back through the list.

const NAMES: PackedStringArray = ["Consolas", "Cascadia Mono", "DejaVu Sans Mono", "Liberation Mono", "Courier New", "monospace"]
static var _font: SystemFont = null


static func font() -> SystemFont:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = NAMES
	return _font


## Gives a text box the fixed-width face; the size stays the shared theme's list/details size (14 px, #115).
static func apply(control: Control) -> void:
	control.add_theme_font_override("font", font())

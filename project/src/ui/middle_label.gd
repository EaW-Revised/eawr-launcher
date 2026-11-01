class_name MiddleLabel
extends Label
## A one-line Label that never clips silently: when the text is wider than the label it shows head…tail and
## puts the whole text in the tooltip. Set `full_text` instead of `text`.

var full_text: String = "":
	set(value):
		full_text = value
		_refit()


func _init() -> void:
	clip_text = true
	custom_minimum_size.x = 24.0
	resized.connect(_refit)


func _refit() -> void:
	var font: Font = get_theme_font("font")
	var size_px: int = get_theme_font_size("font_size")
	text = TextFit.middle(full_text, font, size_px, size.x)
	tooltip_text = full_text if text != full_text else ""

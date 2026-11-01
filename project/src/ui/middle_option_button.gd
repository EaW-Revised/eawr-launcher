class_name MiddleOptionButton
extends OptionButton
## An OptionButton whose closed face shows the selected entry cut in the middle when it is too wide; the
## drop-down list and the tooltip keep the whole text.


func _init() -> void:
	clip_text = true
	fit_to_longest_item = false
	custom_minimum_size.x = 120.0
	resized.connect(refit)
	item_selected.connect(func(_index: int) -> void: refit())


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW:
		refit.call_deferred()


func refit() -> void:
	if selected < 0 or selected >= item_count:
		return
	var full: String = get_item_text(selected)
	var inner: float = size.x - 40.0
	text = TextFit.middle(full, get_theme_font("font"), get_theme_font_size("font_size"), inner)
	tooltip_text = full if text != full else ""

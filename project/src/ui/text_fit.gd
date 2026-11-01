class_name TextFit
extends RefCounted
## Shortens text in the MIDDLE so the distinguishing end of a path or id stays visible.

const ELLIPSIS: String = "…"


## text if it fits `width` pixels with this font, otherwise head + "…" + tail (the tail gets the larger share).
static func middle(text: String, font: Font, font_size: int, width: float) -> String:
	if width <= 0.0 or text.is_empty() or font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
		return text
	var low: int = 0
	var high: int = text.length() - 1
	var best: String = ELLIPSIS
	while low <= high:
		var kept: int = (low + high) / 2
		var tail: int = ceili(kept * 0.6)
		var candidate: String = text.left(kept - tail) + ELLIPSIS + text.right(tail)
		if font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
			best = candidate
			low = kept + 1
		else:
			high = kept - 1
	return best

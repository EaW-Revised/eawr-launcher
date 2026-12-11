class_name ConflictLook
extends RefCounted
## How the file view words and colours its sections.

const TITLES: Dictionary = {"wins": "Wins over", "loses": "Loses to", "dead": "Never read", "only": "No conflicts"}
const SIGNS: Dictionary = {"wins": "+", "loses": "-", "dead": "-", "only": ""}
const TONES: Dictionary = {"wins": Color("8fe3b0"), "loses": Color("ffaaaa"), "dead": Color("ffaaaa"), "only": Color("e0e0e0")}


static func tone(section: String) -> Color:
	var color: Color = TONES[section]
	return color


## "+1,234" (or "1,234" for a section without a sign); "0" when empty.
static func count_text(section: String, count: int) -> String:
	return (str(SIGNS[section]) if count > 0 else "") + CountText.grouped(count)


static func files_text(count: int) -> String:
	return " file" if count == 1 else " files"


static func is_sound(path: String) -> bool:
	return path.get_extension().to_lower() in ["wav", "mp3"]

class_name UpdateVersion
extends RefCounted
## Release versions: "v0.3.1", "0.3.2", the 4-part hotfix "0.3.8.1", "0.3.2-preview.1". A missing 4th part
## counts as 0, so 0.3.8 < 0.3.8.1 < 0.3.9. A suffix after "-" makes a pre-release that sorts before the
## plain release. Anything else does not parse.

const MAX_LENGTH: int = 40
const MIN_PARTS: int = 3
const MAX_PARTS: int = 4


## {"parts": [major, minor, patch, hotfix], "pre": String} or {} when the text is not a version.
static func parse(text: String) -> Dictionary:
	var body: String = text.strip_edges()
	if body.begins_with("v"):
		body = body.substr(1)
	if body.is_empty() or body.length() > MAX_LENGTH:
		return {}
	var pre: String = ""
	var dash: int = body.find("-")
	if dash >= 0:
		pre = body.substr(dash + 1)
		body = body.substr(0, dash)
		if pre.is_empty() or not _identifiers_valid(pre):
			return {}
	var numbers: PackedStringArray = body.split(".")
	if numbers.size() < MIN_PARTS or numbers.size() > MAX_PARTS:
		return {}
	var parts: Array[int] = []
	for number: String in numbers:
		if not number.is_valid_int() or number.begins_with("+") or number.begins_with("-") or number.length() > 6:
			return {}
		parts.append(int(number))
	while parts.size() < MAX_PARTS:
		parts.append(0)
	return {"parts": parts, "pre": pre}


static func is_valid(text: String) -> bool:
	return not parse(text).is_empty()


static func is_prerelease(text: String) -> bool:
	return not str(parse(text).get("pre", "")).is_empty()


## -1, 0 or 1. An unparsable text sorts below every valid version.
static func compare(first: String, second: String) -> int:
	var a: Dictionary = parse(first)
	var b: Dictionary = parse(second)
	if a.is_empty() or b.is_empty():
		return signi(int(not a.is_empty()) - int(not b.is_empty()))
	var parts_a: Array = a["parts"]
	var parts_b: Array = b["parts"]
	for index: int in MAX_PARTS:
		var difference: int = signi(UpdateData.integer(parts_a[index]) - UpdateData.integer(parts_b[index]))
		if difference != 0:
			return difference
	return _compare_pre(str(a["pre"]), str(b["pre"]))


static func _compare_pre(first: String, second: String) -> int:
	if first == second:
		return 0
	if first.is_empty():
		return 1
	if second.is_empty():
		return -1
	var a: PackedStringArray = first.split(".")
	var b: PackedStringArray = second.split(".")
	for index: int in mini(a.size(), b.size()):
		var x: String = a[index]
		var y: String = b[index]
		if x == y:
			continue
		if x.is_valid_int() and y.is_valid_int():
			return signi(int(x) - int(y))
		if x.is_valid_int() != y.is_valid_int():
			return -1 if x.is_valid_int() else 1
		return -1 if x < y else 1
	return signi(a.size() - b.size())


static func _identifiers_valid(pre: String) -> bool:
	for part: String in pre.split("."):
		if part.is_empty():
			return false
		for index: int in part.length():
			var code: int = part.unicode_at(index)
			var ok: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122)
			if not ok:
				return false
	return true

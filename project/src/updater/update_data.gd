class_name UpdateData
extends RefCounted
## Typed reads of untyped JSON values. The project treats casts and conversions of Variant as errors, so every
## value that comes out of parsed JSON or a result dictionary passes through one of these.


static func dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func list(value: Variant) -> Array:
	return value if value is Array else []


static func text(value: Variant) -> String:
	return value if value is String else ""


static func flag(value: Variant) -> bool:
	return value is bool and value == true


static func number(value: Variant) -> float:
	if value is float or value is int:
		var result: float = value
		return result
	return 0.0


static func integer(value: Variant) -> int:
	return int(number(value))


static func bytes(value: Variant) -> PackedByteArray:
	return value if value is PackedByteArray else PackedByteArray()


static func strings(value: Variant) -> PackedStringArray:
	return value if value is PackedStringArray else PackedStringArray()


## Validate all digits while saturating before conversion, including values beyond a signed integer.
static func bounded_header(value: String, maximum: int) -> int:
	var digits: String = value.strip_edges().trim_prefix("+")
	var bounded: int = 0
	for index: int in digits.length():
		var digit: int = digits.unicode_at(index) - 48
		if digit < 0 or digit > 9:
			return 0
		bounded = mini(maximum, bounded * 10 + digit)
	return bounded

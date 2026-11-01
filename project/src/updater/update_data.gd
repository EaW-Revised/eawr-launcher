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

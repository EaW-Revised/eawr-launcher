class_name CountText
extends RefCounted
## A count as the player reads it. The service's JSON numbers parse as floats, and str(7378.0) is "7378.0".


static func whole(value: Variant) -> String:
	return str(int(str(value)))


static func grouped(value: Variant) -> String:
	var digits: String = whole(value)
	var start: int = 1 if digits.begins_with("-") else 0
	var at: int = digits.length() - 3
	while at > start:
		digits = digits.substr(0, at) + "," + digits.substr(at)
		at -= 3
	return digits

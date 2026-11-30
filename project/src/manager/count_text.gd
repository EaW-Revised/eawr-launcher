class_name CountText
extends RefCounted
## A count as the player reads it. The service's JSON numbers parse as floats, and str(7378.0) is "7378.0".


static func whole(value: Variant) -> String:
	return str(int(str(value)))

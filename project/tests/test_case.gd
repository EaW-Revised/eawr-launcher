class_name TestCase
extends RefCounted
## Base of every tests/test_*.gd file. The runner calls each method whose name starts with "test_"
## on a fresh instance and reports the failures recorded through the check helpers.

var failures: PackedStringArray = PackedStringArray()


func check(condition: bool, message: String) -> bool:
	if not condition:
		failures.append(message)
	return condition


func check_equal(actual: Variant, expected: Variant, message: String) -> bool:
	if typeof(actual) == typeof(expected) and actual == expected:
		return true
	failures.append("%s: got %s, expected %s" % [message, var_to_str(actual), var_to_str(expected)])
	return false


func check_contains(text: String, part: String, message: String) -> bool:
	if text.contains(part):
		return true
	failures.append("%s: %s does not contain %s" % [message, text.c_escape(), part.c_escape()])
	return false

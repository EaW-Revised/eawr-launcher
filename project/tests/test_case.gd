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


## Tests write under user://; they may only run where tools/run_tests.py put user:// inside a throwaway folder.
## Returns "" when the user folder lies inside EAWR_TEST_USER_ROOT, otherwise why the run must stop.
static func sandbox_problem() -> String:
	var root: String = OS.get_environment("EAWR_TEST_USER_ROOT").replace("\\", "/").simplify_path()
	var user_dir: String = OS.get_user_data_dir().replace("\\", "/").simplify_path()
	if root.is_empty():
		return "EAWR_TEST_USER_ROOT is not set; start the tests with tools/run_tests.py (user folder %s)" % user_dir
	if not (user_dir + "/").to_lower().begins_with(root.to_lower().trim_suffix("/") + "/"):
		return "the user folder %s is not inside the test root %s" % [user_dir, root]
	return ""

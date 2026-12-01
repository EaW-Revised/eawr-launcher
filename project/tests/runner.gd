extends Node
## Headless test runner scene (tests/runner.tscn); tools/run_tests.py starts it.
##
## Finds res://tests/test_*.gd, runs every test_* method on a fresh instance, prints one line per test
## ("PASS file::method" or "FAIL file::method: reason") and one "TEST-SUMMARY {json}" line, then quits
## with exit code 0 when everything passed and 1 otherwise.
## User argument --filter=<text> runs only tests whose "file::method" contains the text.
## Refuses to run (exit 3) unless user:// lies inside EAWR_TEST_USER_ROOT (set by tools/run_tests.py), so a
## direct Godot start can never write test files into the real launcher's user folder.

const TESTS_DIR: String = "res://tests"


func _ready() -> void:
	var problem: String = TestCase.sandbox_problem()
	if not problem.is_empty():
		print("TEST-SANDBOX refused: " + problem)
		get_tree().quit(3)
		return
	print("TEST-USER-DIR " + OS.get_user_data_dir())
	var filter: String = ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--filter="):
			filter = argument.trim_prefix("--filter=")
	var results: Array[Dictionary] = []
	for file_name: String in _test_files():
		results.append_array(await _run_file(file_name, filter))
	var failed: int = 0
	for result: Dictionary in results:
		if not result["passed"]:
			failed += 1
	var summary: Dictionary = {"total": results.size(), "passed": results.size() - failed, "failed": failed}
	print("TEST-SUMMARY " + JSON.stringify(summary, "", true))
	get_tree().quit(0 if failed == 0 and results.size() > 0 else 1)


static func _test_files() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	for file_name: String in DirAccess.get_files_at(TESTS_DIR):
		if file_name.begins_with("test_") and file_name.ends_with(".gd"):
			names.append(file_name)
	names.sort()
	return names


static func _run_file(file_name: String, filter: String) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var script: GDScript = load(TESTS_DIR.path_join(file_name))
	if script == null or not script.can_instantiate():
		print("FAIL %s::<load>: the script does not compile" % file_name)
		results.append({"name": file_name + "::<load>", "passed": false})
		return results
	var methods: PackedStringArray = PackedStringArray()
	for method: Dictionary in script.get_script_method_list():
		var method_name: String = method["name"]
		if method_name.begins_with("test_") and not methods.has(method_name):
			methods.append(method_name)
	methods.sort()
	for method_name: String in methods:
		var test_name: String = "%s::%s" % [file_name, method_name]
		if not filter.is_empty() and not test_name.contains(filter):
			continue
		var instance: Object = script.new()
		var test_case: TestCase = instance as TestCase
		if test_case == null:
			print("FAIL %s: the script does not extend TestCase" % test_name)
			results.append({"name": test_name, "passed": false})
			continue
		# A test may be a coroutine (it awaits frames); a plain test returns at once.
		await test_case.call(method_name)
		var passed: bool = test_case.failures.is_empty()
		if passed:
			print("PASS %s" % test_name)
		else:
			print("FAIL %s: %s" % [test_name, " | ".join(test_case.failures)])
		results.append({"name": test_name, "passed": passed})
	return results

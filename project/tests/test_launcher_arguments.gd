extends TestCase
## Argument-vector handling only; no child processes or native user paths.


func test_user_data_path_is_forwarded_as_one_verbatim_argument() -> void:
	var folder: String = "synthetic root/Mods settings/\u00e9 profile"
	var options: Dictionary = LauncherArguments.parse(PackedStringArray([
		"--eawr-mods-service", "synthetic service.exe", "--", "--user-data", folder]))
	check_equal(LauncherArguments.service_arguments(options), PackedStringArray(["--user-data", folder]), "spaces and Unicode preserved")
	check_equal(options.get("--eawr-mods-service"), "synthetic service.exe", "service path remains separate")


func test_equals_form_and_ordinary_engine_options_are_supported() -> void:
	var options: Dictionary = LauncherArguments.parse(PackedStringArray([
		"--headless", "--user-data=synthetic folder", "--eawr-game-root", "synthetic game",
		"--quit-after-frames", "3", "--eawr-spawn-token=token"]))
	check_equal(LauncherArguments.service_arguments(options), PackedStringArray(["--user-data", "synthetic folder"]), "equals form forwarded")
	check_equal(options.get("--eawr-game-root"), "synthetic game", "game option preserved")
	check_equal(options.get("--quit-after-frames"), "3", "smoke option preserved")
	check_equal(options.get("--eawr-spawn-token"), "token", "existing options accept equals form")
	check(not options.has("--headless"), "engine flag not forwarded")


func test_missing_or_empty_user_data_keeps_service_default() -> void:
	for tokens: PackedStringArray in [PackedStringArray(), PackedStringArray(["--user-data"]),
		PackedStringArray(["--user-data="]), PackedStringArray(["--user-data", "--eawr-game-root", "game"])]:
		check(LauncherArguments.service_arguments(LauncherArguments.parse(tokens)).is_empty(), "no accidental service user-data override")


func test_only_user_data_is_added_to_service_arguments() -> void:
	var options: Dictionary = LauncherArguments.parse(PackedStringArray([
		"--user-data", "first", "--user-data", "last", "--eawr-game-root", "game", "--quit-after-frames", "5"]))
	check_equal(LauncherArguments.service_arguments(options), PackedStringArray(["--user-data", "last"]), "last explicit folder wins; manager/game flags stay local")


func test_user_data_comes_from_the_launch_loop_file_when_not_given() -> void:
	var action: Callable = func(path: String) -> String: return LauncherArguments.user_data({"--eawr-launch-loop": path})
	check_equal(action.call("some/data/launcher/next-action.json"), "some/data", "the folder over the loop file's")
	check_equal(action.call("some/data/instances/3/launcher/next-action.json"), "some/data", "an additional instance")
	check_equal(action.call("some/data/instances/9/launcher/next-action.json"), "some/data/instances/9", "no instance number")
	check_equal(LauncherArguments.user_data({"--user-data": "given", "--eawr-launch-loop": "some/data/launcher/a.json"}), "given", "explicit wins")
	check_equal(LauncherArguments.user_data({}), "", "neither")

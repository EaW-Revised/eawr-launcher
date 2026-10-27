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


func test_service_steamdata_title_precedes_known_cache_and_rename_precedes_title() -> void:
	var settings: String = "user://test-small-backlog-names.json"
	DirAccess.remove_absolute(settings)
	var names: LayerNames = LayerNames.new(settings)
	var key: String = "workshop:1770851727"
	names.cached_titles = {"1770851727": "Cached Steam title"}
	check_equal(names.display(key, "Service steamdata title"), "Service steamdata title", "resolved local title beats known/cache")
	check(names.rename(key, "Player name"), "rename saved")
	check_equal(names.display(key, "Service steamdata title"), "Player name", "rename has highest precedence")
	DirAccess.remove_absolute(settings)

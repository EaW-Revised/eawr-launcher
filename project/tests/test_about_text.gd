extends TestCase
## Every version string comes from config/version or the service hello.


func _hello() -> Dictionary:
	return {"protocol": {"major": 1, "minor": 8}, "service_version": "0.1.0",
		"engine_build": "0.1.0+abc123+gcsync4", "game_release": "0.1.0"}


func test_title_and_details_use_the_project_version() -> void:
	var version: String = str(ProjectSettings.get_setting("application/config/version"))
	check(not version.is_empty() and version != "0.0.0", "project has a version")
	check_equal(AboutText.title(), "Revised Launcher " + version, "title carries the launcher version")
	check_contains(AboutText.details(_hello()), "Launcher " + version, "details carry the launcher version")
	check_equal(ServiceProtocol.client_version(), version, "hello client_version is the same value")


func test_details_show_the_game_build_as_reported() -> void:
	var text: String = AboutText.details(_hello())
	check_contains(text, "Game build 0.1.0+abc123+gcsync4", "engine build shown")
	check_contains(text, "Service 0.1.0", "service version")
	check_contains(text, "Protocol 1.8", "protocol")
	check(not text.contains("Game release"), "game release equal to the service version is not a second version")


func test_game_release_shown_when_it_differs_and_missing_is_unknown() -> void:
	var hello: Dictionary = _hello()
	hello["game_release"] = "0.3.2f"
	check_contains(AboutText.details(hello), "Game release 0.3.2f", "distinct game release shown")
	var old: Dictionary = _hello()
	old.erase("game_release")
	check(not AboutText.details(old).contains("Game release"), "older service without game_release shows no unknown release")
	check_equal(AboutText.version_cell(null), "", "null version is empty")
	check_equal(AboutText.version_cell("1.2"), "1.2", "version text kept")
	check_equal(AboutText.version_cell(null), AboutText.version_cell(""), "missing and empty alike")
	var text: String = AboutText.details({})
	check_contains(text, "Game build unknown", "missing build is unknown, not invented")
	check_contains(text, "Protocol unknown.unknown", "missing protocol")


func test_native_window_title_uses_exact_version_without_debug_suffix() -> void:
	var titles: Array[String] = []
	AboutText.set_native_title(func(value: String) -> void: titles.append(value))
	check_equal(titles, ["Revised Launcher " + ServiceProtocol.client_version()], "native setter receives the exact title")


func test_copy_details_name_the_renderer_of_the_last_start() -> void:
	var info: Dictionary = RenderBanner.parse("Vulkan 1.4.359 - Forward+ - Using Device #0: AMD - AMD Radeon RX 7900 XTX
")
	check_equal(AboutText.renderer(info), " | Last game start Vulkan 1.4.359 on AMD Radeon RX 7900 XTX", "one more part of the details")
	check_equal(AboutText.renderer({}), "", "nothing when the game has not started yet")

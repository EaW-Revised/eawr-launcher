extends TestCase
## The "Last start" line: the engine banner of the game's last start, read from its godot.log.


func test_parses_the_direct3d_12_banner() -> void:
	var info: Dictionary = RenderBanner.parse("Godot Engine v4.7.2.stable\nD3D12 12_0 - Forward+ - Using Device #0: NVIDIA - NVIDIA GeForce RTX 4070\n")
	check_equal(info.get("api"), "Direct3D 12", "api")
	check_equal(info.get("level"), "12_0", "feature level")
	check_equal(info.get("device"), "NVIDIA GeForce RTX 4070", "device")
	check_equal(RenderBanner.line(info, ""), "Last start: Direct3D 12 12_0 on NVIDIA GeForce RTX 4070.", "line")


func test_parses_the_vulkan_banner_with_crlf() -> void:
	var info: Dictionary = RenderBanner.parse("Vulkan 1.3.260 - Forward+ - Using Device #0: AMD - AMD Radeon RX 7800 XT\r\nmore\r\n")
	check_equal(info.get("api"), "Vulkan", "api")
	check_equal(info.get("device"), "AMD Radeon RX 7800 XT", "device without the line ending")


func test_other_text_is_no_banner() -> void:
	check(RenderBanner.parse("").is_empty(), "empty log")
	check(RenderBanner.parse("OpenGL API 3.3 - Compatibility - Using Device: Intel - UHD\n").is_empty(), "Compatibility is not a game renderer")
	check_equal(RenderBanner.line({}, ""), "Last start: no renderer line in the game log yet.", "no banner")


func test_a_start_that_ignored_the_request_says_so() -> void:
	var info: Dictionary = RenderBanner.parse("Vulkan 1.3.260 - Forward+ - Using Device #0: NVIDIA - NVIDIA GeForce RTX 4060\n")
	check(RenderBanner.line(info, "d3d12").contains("asks for Direct3D 12; that start used Vulkan"), "mismatch named")
	check(not RenderBanner.line(info, "").contains("asks for"), "default asks nothing")


func test_launch_flags_keep_the_default_byte_identical() -> void:
	check(not LaunchFlags.build(60, false, false, "").has("render_driver"), "default writes no key")
	check_equal(LaunchFlags.build(60, false, false, "d3d12").get("render_driver"), "d3d12", "d3d12 is written")
	check(not LaunchFlags.build(60, false, false, "vulkan").has("render_driver"), "only d3d12 is ever written")
	check_equal(LaunchFlags.render_driver({"render_driver": "d3d12"}, "Windows"), "d3d12", "Windows reads it")
	check_equal(LaunchFlags.render_driver({"render_driver": "d3d12"}, "Linux"), "", "Linux never uses it")
	check_equal(LaunchFlags.render_driver({"render_driver": "dx9"}, "Windows"), "", "unknown value is the default")

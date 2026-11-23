extends TestCase
## After a GPU timeout (TDR) the launcher, on Godot's native OpenGL driver, could block in its next buffer swap and
## never return (game#8306). On Windows the launcher therefore draws through ANGLE, which runs the same
## Compatibility renderer on Direct3D 11: a removed device is reported instead of blocking the swap. The native
## OpenGL driver stays as the fallback, so a machine without a usable D3D11 still starts. The engine reads the
## Windows override from project.godot, so these tests read the file itself (ProjectSettings does not resolve the
## ".windows" override on the Linux test host).

const PROJECT_FILE: String = "res://project.godot"
const SECTION: String = "rendering"
const DRIVER_KEY: String = "gl_compatibility/driver.windows"
const FALLBACK_KEY: String = "gl_compatibility/fallback_to_native"
const METHOD_KEY: String = "renderer/rendering_method"


func _load_project() -> ConfigFile:
	var config: ConfigFile = ConfigFile.new()
	var error: int = config.load(PROJECT_FILE)
	check_equal(error, OK, "project.godot loads")
	return config


func test_windows_uses_angle_so_a_removed_device_is_reported_not_a_hung_swap() -> void:
	var config: ConfigFile = _load_project()
	check(config.has_section_key(SECTION, DRIVER_KEY), "the project sets the Windows OpenGL driver")
	check_equal(config.get_value(SECTION, DRIVER_KEY, ""), "opengl3_angle", "Windows draws through ANGLE")


func test_native_opengl_stays_available_as_the_fallback() -> void:
	var config: ConfigFile = _load_project()
	check(config.has_section_key(SECTION, FALLBACK_KEY), "the project sets the native fallback explicitly")
	check_equal(config.get_value(SECTION, FALLBACK_KEY, false), true, "a machine without ANGLE falls back to native OpenGL")


func test_the_compatibility_renderer_is_unchanged() -> void:
	var config: ConfigFile = _load_project()
	check_equal(config.get_value(SECTION, METHOD_KEY, ""), "gl_compatibility", "the launcher keeps the Compatibility renderer")

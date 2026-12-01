extends TestCase
## The exported launcher must not show Godot's logo while it starts (#28), the same neutral choice as the game's
## own splash: no boot image, black background. The engine reads these before any script runs, so the test reads
## project.godot itself.

const PROJECT_FILE: String = "res://project.godot"
const SECTION: String = "application"


func _load_project() -> ConfigFile:
	var config: ConfigFile = ConfigFile.new()
	var error: int = config.load(PROJECT_FILE)
	check_equal(error, OK, "project.godot loads")
	return config


func test_the_boot_splash_shows_no_image() -> void:
	var config: ConfigFile = _load_project()
	check(config.has_section_key(SECTION, "boot_splash/show_image"), "the project sets the boot image explicitly")
	check_equal(config.get_value(SECTION, "boot_splash/show_image", true), false, "no Godot logo at start")


func test_the_boot_splash_background_is_black() -> void:
	var config: ConfigFile = _load_project()
	check_equal(config.get_value(SECTION, "boot_splash/bg_color", Color.WHITE), Color(0, 0, 0, 1), "a neutral black start")

extends TestCase
## The engine's accessibility bridge can end the whole launcher: when an update was offered while any program that reads
## windows (UI Automation) was running, the bridge got a tree it refuses and aborted with 0xC0000409 (game#11207). With
## support "always on" that hit players who use no screen reader at all. On "auto" the engine only feeds the bridge while a
## screen reader runs, so screen readers keep working and nobody else is exposed.
## It was "always on" because Windows' IsHungAppWindow flags an idle Godot window (game#8018). EAWR no longer reads that
## flag: its supervisor asks the window itself with a timed message, which an idle launcher answers.

const ACCESSIBILITY_SETTING: String = "accessibility/general/accessibility_support"
## Godot's AccessibilityMode enum: 0 auto (only with a screen reader), 1 always on, 2 disabled.
const AUTO: int = 0


func test_accessibility_support_only_runs_with_a_screen_reader_so_an_update_offer_cannot_end_the_launcher() -> void:
	# The file itself: "auto" is also the engine's default, so only the file shows that the choice is explicit.
	var config: ConfigFile = ConfigFile.new()
	check_equal(config.load("res://project.godot"), OK, "project.godot loads")
	check(config.has_section_key("accessibility", "general/accessibility_support"), "the project sets accessibility support explicitly")
	var value: Variant = ProjectSettings.get_setting(ACCESSIBILITY_SETTING)
	check(value is int, "the setting is an integer mode")
	if value is int:
		var mode: int = value
		check_equal(mode, AUTO, "accessibility support is 'auto' (not always on)")

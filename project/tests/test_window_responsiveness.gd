extends TestCase
## Windows decides "this window does not respond" (IsHungAppWindow, which the EAWR supervisor reads for its
## "Revised Launcher is busy" prompt) from the message pump alone. Godot 4.7 pumps with filtered PeekMessage calls; with an
## empty queue Windows does not count those as pumping, so an idle launcher window was reported as hung from about
## seven seconds after it opened until the next click, although it answered SendMessage in a few milliseconds
## (game#8018, measured on an empty Godot project, stock 4.7.2 and the EAWR build, DEBUG and release).
## With accessibility support always on, the engine idles in MsgWaitForMultipleObjects(QS_ALLINPUT) instead, which
## Windows treats as "waiting for input": the flag then means a real stall only. Keep this setting.

const ACCESSIBILITY_SETTING: String = "accessibility/general/accessibility_support"
## Godot's AccessibilityMode enum: 0 auto (only with a screen reader), 1 always on, 2 disabled.
const ALWAYS: int = 1


func test_accessibility_support_is_always_on_so_an_idle_window_is_not_reported_as_hung() -> void:
	check(ProjectSettings.has_setting(ACCESSIBILITY_SETTING), "the project sets accessibility support explicitly")
	var value: Variant = ProjectSettings.get_setting(ACCESSIBILITY_SETTING)
	check(value is int, "the setting is an integer mode")
	if value is int:
		var mode: int = value
		check_equal(mode, ALWAYS, "accessibility support is 'always on' (not auto or disabled)")

extends ManagerTestCase
## The non-blocking "fewer than 8 hardware threads" notice and its Options checkbox.

const SETTINGS: String = "user://test-thread-warning.json"
const WORDING: String = "Below the minimum of 8 hardware threads (4 cores / 8 threads): unsupported, stick to the base game"


func _clean() -> void:
	DirAccess.remove_absolute(SETTINGS)


func _warning_for(count: int, enabled: bool) -> bool:
	var model: ManagerModel = _open([], false, false, 4, [], JSON.stringify({"warn_low_thread_count": enabled}))
	var screen: ManagerScreen = _screen(model)
	screen.processor_count = count
	screen.render()
	var warning: Label = screen.get_node("%ThreadWarning") as Label
	check_equal(warning.text, WORDING, "exact wording")
	var shown: bool = warning.visible
	check_equal((screen.get_node("%Play") as Button).disabled, not model.can_play(), "Play state not touched by the warning")
	screen.free()
	_finish(model)
	return shown


func test_shown_for_seven_threads() -> void:
	check(_warning_for(7, true), "7 threads shows the warning")


func test_hidden_for_eight_threads() -> void:
	check(not _warning_for(8, true), "8 threads hides the warning")


func test_hidden_when_option_is_off() -> void:
	check(not _warning_for(2, false), "option off hides the warning")


func test_option_defaults_on_and_persists() -> void:
	_clean()
	check(LayerNames.new(SETTINGS).thread_warning_enabled(), "default shown")
	var names: LayerNames = LayerNames.new(SETTINGS)
	check(names.remember_launched_profile("p1"), "other setting written")
	check(names.set_thread_warning_enabled(false), "off saved")
	check(not LayerNames.new(SETTINGS).thread_warning_enabled(), "off survives restart")
	check_equal(LayerNames.new(SETTINGS).last_launched_profile(), "p1", "other settings kept")
	_clean()


func test_checkbox_toggles_the_notice() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	screen.processor_count = 4
	screen.render()
	var option: CheckBox = screen.get_node("%ThreadWarningOption") as CheckBox
	var warning: Label = screen.get_node("%ThreadWarning") as Label
	check(option.button_pressed and warning.visible, "default: option on, warning shown")
	option.button_pressed = false
	check(not warning.visible, "unchecking hides the warning")
	check(not LayerNames.new(NAMES_PATH).thread_warning_enabled(), "unchecked state saved")
	screen.free()
	_finish(model)

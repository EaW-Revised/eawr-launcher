extends TestCase


func test_line_reports_rates_sleep_requests_and_focus() -> void:
	var line: String = IdleDiagnostics.format(60.0, 3600, 6, {"low_processor": true, "sleep_usec": 16000, "mode": "attended",
		"requests": PackedStringArray(["records.index", "loadcheck.start"]), "focused": false, "minimized": false})
	check_contains(line, "eawr-mods: idle-stats", "tag")
	check_contains(line, "iterations_per_s=60.0", "iterations")
	check_contains(line, "drawn_per_s=0.10", "drawn frames")
	check_contains(line, "low_processor=true sleep_ms=16 mode=attended", "engine settings")
	check_contains(line, "requests=2 [records.index,loadcheck.start]", "open requests")
	check_contains(line, "focused=false minimized=false", "focus")


func test_sample_is_due_after_a_minute_and_starts_the_next_window() -> void:
	var diagnostics: IdleDiagnostics = IdleDiagnostics.new(1000, 10, 2)
	check(not diagnostics.due(60999), "not due before a minute")
	check(diagnostics.due(61000), "due after a minute")
	var line: String = diagnostics.sample(61000, 3610, 2, {})
	check_contains(line, "iterations_per_s=60.0", "rate over the window")
	check_contains(line, "drawn_per_s=0.00", "no frames drawn")
	check(not diagnostics.due(61001), "the next window starts at the sample")


func test_quiet_attended_window_sleeps_longer_until_input() -> void:
	var governor: IdleGovernor = IdleGovernor.new()
	var saved_mode: bool = OS.low_processor_usage_mode
	var saved_sleep: int = OS.low_processor_usage_mode_sleep_usec
	governor.update(true, false, false, false)
	governor.note_input(1000)
	governor.note_time(1000 + IdleGovernor.QUIET_AFTER_MSEC - 1)
	check_equal(governor.current_sleep_usec(), IdleGovernor.ATTENDED_SLEEP_USEC, "not quiet yet")
	governor.note_time(1000 + IdleGovernor.QUIET_AFTER_MSEC)
	check_equal(governor.current_sleep_usec(), IdleGovernor.QUIET_SLEEP_USEC, "quiet after the idle time")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.QUIET_SLEEP_USEC, "engine sleep follows")
	governor.note_requests(true)
	check_equal(governor.current_sleep_usec(), IdleGovernor.ATTENDED_SLEEP_USEC, "an open request keeps the normal rate")
	governor.note_requests(false)
	governor.note_input(20000)
	check_equal(governor.current_sleep_usec(), IdleGovernor.ATTENDED_SLEEP_USEC, "input restores the normal rate")
	governor.note_time(20000 + IdleGovernor.QUIET_AFTER_MSEC)
	governor.update(false, false, true, false)
	check_equal(governor.current_sleep_usec(), IdleGovernor.UNATTENDED_SLEEP_USEC, "unattended wins over quiet")
	OS.low_processor_usage_mode = saved_mode
	OS.low_processor_usage_mode_sleep_usec = saved_sleep


func test_long_idle_attended_window_drops_to_the_long_sleep_until_input() -> void:
	var governor: IdleGovernor = IdleGovernor.new()
	var saved_mode: bool = OS.low_processor_usage_mode
	var saved_sleep: int = OS.low_processor_usage_mode_sleep_usec
	governor.update(true, false, false, false)
	governor.note_input(1000)
	governor.note_time(1000 + IdleGovernor.DEEP_AFTER_MSEC - 1)
	check_equal(governor.current_sleep_usec(), IdleGovernor.QUIET_SLEEP_USEC, "quiet, not deep yet")
	governor.note_time(1000 + IdleGovernor.DEEP_AFTER_MSEC)
	check_equal(governor.current_sleep_usec(), IdleGovernor.UNATTENDED_SLEEP_USEC, "deep idle: about four wakeups a second")
	governor.note_requests(true)
	check_equal(governor.current_sleep_usec(), IdleGovernor.ATTENDED_SLEEP_USEC, "an open request keeps the normal rate")
	governor.note_requests(false)
	governor.note_input(200000)
	check_equal(governor.current_sleep_usec(), IdleGovernor.ATTENDED_SLEEP_USEC, "input restores the normal rate")
	OS.low_processor_usage_mode = saved_mode
	OS.low_processor_usage_mode_sleep_usec = saved_sleep

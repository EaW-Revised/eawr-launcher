extends TestCase


func test_choice_is_unattended_only_while_a_game_is_active_and_the_window_is_not_in_use() -> void:
	check_equal(IdleGovernor.choose(true, false, false), IdleGovernor.Mode.ATTENDED, "focused, no game")
	check_equal(IdleGovernor.choose(false, false, false), IdleGovernor.Mode.ATTENDED, "unfocused, no game keeps full rate")
	check_equal(IdleGovernor.choose(false, true, false), IdleGovernor.Mode.ATTENDED, "minimized, no game")
	check_equal(IdleGovernor.choose(true, false, true), IdleGovernor.Mode.ATTENDED, "focused with a game")
	check_equal(IdleGovernor.choose(false, false, true), IdleGovernor.Mode.UNATTENDED, "unfocused with a game")
	check_equal(IdleGovernor.choose(false, true, true), IdleGovernor.Mode.UNATTENDED, "minimized with a game")
	check_equal(IdleGovernor.choose(true, true, true), IdleGovernor.Mode.UNATTENDED, "minimized wins over a stale focus flag")


func test_apply_sets_low_processor_mode_and_reports_only_real_changes() -> void:
	var saved_mode: bool = OS.low_processor_usage_mode
	var saved_sleep: int = OS.low_processor_usage_mode_sleep_usec
	var governor: IdleGovernor = IdleGovernor.new()
	check(governor.apply(IdleGovernor.Mode.ATTENDED), "the first apply always writes the settings")
	check(OS.low_processor_usage_mode, "low-processor mode is on while attended")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.ATTENDED_SLEEP_USEC, "attended sleep")
	check(not governor.apply(IdleGovernor.Mode.ATTENDED), "same mode again changes nothing")
	check(governor.apply(IdleGovernor.Mode.UNATTENDED), "switching to unattended reports a change")
	check(governor.is_unattended(), "mode is unattended")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.UNATTENDED_SLEEP_USEC, "unattended sleep")
	check(governor.apply(IdleGovernor.Mode.ATTENDED), "waking up reports a change")
	check(not governor.is_unattended(), "mode is attended again")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.ATTENDED_SLEEP_USEC, "attended sleep restored")
	OS.low_processor_usage_mode = saved_mode
	OS.low_processor_usage_mode_sleep_usec = saved_sleep


func test_unattended_loop_wakes_a_few_times_per_second() -> void:
	var wakeups_per_second: float = 1000000.0 / float(IdleGovernor.sleep_usec(IdleGovernor.Mode.UNATTENDED))
	check(wakeups_per_second <= 5.0, "at most five wakeups per second while unattended")
	check(wakeups_per_second >= 2.0, "the one-second polls still run on time")
	check(IdleGovernor.sleep_usec(IdleGovernor.Mode.ATTENDED) <= 33000, "attended input stays within two frames")

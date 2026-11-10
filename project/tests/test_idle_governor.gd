extends WorkshopWatchTestCase

var _saved_mode: bool = OS.low_processor_usage_mode
var _saved_sleep: int = OS.low_processor_usage_mode_sleep_usec


func _restore_engine() -> void:
	OS.low_processor_usage_mode = _saved_mode
	OS.low_processor_usage_mode_sleep_usec = _saved_sleep


func test_choice_is_unattended_only_while_a_game_is_active_and_the_window_is_not_in_use() -> void:
	check_equal(IdleGovernor.choose(true, false, false), IdleGovernor.Mode.ATTENDED, "focused, no game")
	check_equal(IdleGovernor.choose(false, false, false), IdleGovernor.Mode.ATTENDED, "unfocused, no game keeps full rate")
	check_equal(IdleGovernor.choose(false, true, false), IdleGovernor.Mode.ATTENDED, "minimized, no game")
	check_equal(IdleGovernor.choose(true, false, true), IdleGovernor.Mode.ATTENDED, "focused with a game")
	check_equal(IdleGovernor.choose(false, false, true), IdleGovernor.Mode.UNATTENDED, "unfocused with a game")
	check_equal(IdleGovernor.choose(false, true, true), IdleGovernor.Mode.UNATTENDED, "minimized with a game")
	check_equal(IdleGovernor.choose(true, true, true), IdleGovernor.Mode.UNATTENDED, "minimized wins over a stale focus flag")


func test_update_sets_low_processor_mode_and_reports_only_mode_changes() -> void:
	var governor: IdleGovernor = IdleGovernor.new()
	check(governor.update(true, false, false, false), "the first update always reports")
	check(OS.low_processor_usage_mode, "low-processor mode is on while attended")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.ATTENDED_SLEEP_USEC, "attended sleep")
	check(not governor.update(true, false, false, false), "same inputs change nothing")
	check(governor.update(false, false, true, false), "game running and focus lost reports a change")
	check(governor.is_unattended(), "mode is unattended")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.UNATTENDED_SLEEP_USEC, "unattended sleep")
	check(not governor.update(false, false, true, false), "still unattended: no change")
	_restore_engine()


func test_focus_in_wakes_the_window_at_once() -> void:
	var governor: IdleGovernor = IdleGovernor.new()
	governor.update(false, false, true, false)
	check(governor.is_unattended(), "unfocused with a game")
	check(governor.update(true, false, true, false), "focus-in changes the mode")
	check(not governor.is_unattended(), "attended again")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.ATTENDED_SLEEP_USEC, "normal rate restored")
	check(governor.update(false, true, true, false), "minimizing with the game running idles it again")
	check(governor.update(true, false, true, false), "restoring wakes it")
	_restore_engine()


func test_game_exit_wakes_an_unfocused_window() -> void:
	var governor: IdleGovernor = IdleGovernor.new()
	governor.update(false, false, true, false)
	check(governor.is_unattended(), "game running, unfocused")
	check(governor.update(false, false, false, false), "the game exited")
	check(not governor.is_unattended(), "attended after the game exit even without focus")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.ATTENDED_SLEEP_USEC, "normal rate restored")
	check(governor.update(false, false, true, false), "a new game idles it again")
	_restore_engine()


func test_open_requests_keep_the_normal_rate_while_unattended() -> void:
	var governor: IdleGovernor = IdleGovernor.new()
	governor.update(false, false, true, false)
	check_equal(governor.current_sleep_usec(), IdleGovernor.UNATTENDED_SLEEP_USEC, "idle, no request")
	governor.note_requests(true)
	check_equal(governor.current_sleep_usec(), IdleGovernor.ATTENDED_SLEEP_USEC, "answers are read within a frame")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.ATTENDED_SLEEP_USEC, "engine sleep follows")
	check(governor.is_unattended(), "an open request does not change the mode")
	governor.note_requests(false)
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.UNATTENDED_SLEEP_USEC, "back to the long sleep when answered")
	check(not governor.update(false, false, true, true), "a request opened during update keeps the mode")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.ATTENDED_SLEEP_USEC, "update honours open requests")
	_restore_engine()


func test_unattended_loop_wakes_a_few_times_per_second() -> void:
	var wakeups_per_second: float = 1000000.0 / float(IdleGovernor.sleep_usec(IdleGovernor.Mode.UNATTENDED))
	check(wakeups_per_second <= 5.0, "at most five wakeups per second while unattended")
	check(wakeups_per_second >= 2.0, "the one-second polls still run on time")
	check(IdleGovernor.sleep_usec(IdleGovernor.Mode.ATTENDED) <= 33000, "attended input stays within two frames")


func test_workshop_poll_pauses_while_unattended_and_resumes_after_focus() -> void:
	_open_watch()
	_baseline()
	var governor: IdleGovernor = IdleGovernor.new()
	var count: int = transport.sent.size()
	watch.tick(2.0, governor.workshop_watching(true, true))
	governor.update(false, false, true, false)
	check(not governor.workshop_watching(true, false), "paused while a game runs unfocused, even if visible")
	watch.tick(60.0, governor.workshop_watching(true, false))
	check_equal(transport.sent.size(), count, "no mods.changes request while unattended")
	governor.update(true, false, true, false)
	check(governor.workshop_watching(true, true), "focus resumes the poll")
	watch.tick(2.9, governor.workshop_watching(true, true))
	check_equal(transport.sent.size(), count, "the interval restarts after the pause")
	watch.tick(0.2, governor.workshop_watching(true, true))
	check_equal(transport.sent.size(), count + 1, "first poll three seconds after focus")
	check_equal(transport.sent.back()["method"], "mods.changes", "the usual metadata poll")
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true})
	# A game that exits while the window stays unfocused resumes the poll too.
	governor.update(false, false, true, false)
	governor.update(false, false, false, false)
	check(governor.workshop_watching(true, false), "game exit resumes the poll for a visible window")
	check(not governor.workshop_watching(false, false), "a hidden unfocused window still does not poll")
	_restore_engine()
	_finish_watch()

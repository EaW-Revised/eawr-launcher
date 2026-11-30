extends WorkshopWatchTestCase

var _saved_mode: bool = OS.low_processor_usage_mode
var _saved_sleep: int = OS.low_processor_usage_mode_sleep_usec


func _restore_engine() -> void:
	OS.low_processor_usage_mode = _saved_mode
	OS.low_processor_usage_mode_sleep_usec = _saved_sleep


## A governor whose window has been shown and has presented its first frames.
static func _settled() -> IdleGovernor:
	var governor: IdleGovernor = IdleGovernor.new()
	governor.note_time(0, true, 0)
	governor.note_time(IdleGovernor.SETTLE_MSEC, true, IdleGovernor.SETTLE_FRAMES)
	return governor


func test_choice_is_unattended_whenever_the_window_is_not_focused_or_is_minimized() -> void:
	check_equal(IdleGovernor.choose(true, false, false), IdleGovernor.Mode.ATTENDED, "focused, no game")
	check_equal(IdleGovernor.choose(false, false, false), IdleGovernor.Mode.UNATTENDED, "unfocused, no game: nobody is using it")
	check_equal(IdleGovernor.choose(false, true, false), IdleGovernor.Mode.UNATTENDED, "minimized, no game")
	check_equal(IdleGovernor.choose(true, false, true), IdleGovernor.Mode.ATTENDED, "focused with a game")
	check_equal(IdleGovernor.choose(false, false, true), IdleGovernor.Mode.UNATTENDED, "unfocused with a game")
	check_equal(IdleGovernor.choose(false, true, true), IdleGovernor.Mode.UNATTENDED, "minimized with a game")
	check_equal(IdleGovernor.choose(true, true, true), IdleGovernor.Mode.UNATTENDED, "minimized wins over a stale focus flag")


func test_update_sets_low_processor_mode_and_reports_only_mode_changes() -> void:
	var governor: IdleGovernor = _settled()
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


func test_unfocused_window_stays_slow_with_or_without_a_game() -> void:
	var governor: IdleGovernor = IdleGovernor.new()
	governor.update(false, false, true, false)
	check(governor.is_unattended(), "game running, unfocused")
	check(not governor.update(false, false, false, false), "the game exited: nobody is using the window, still slow")
	check(governor.is_unattended(), "unattended without a game too (issue 8659)")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.UNATTENDED_SLEEP_USEC, "long sleep without a game")
	check(governor.update(true, false, false, false), "focus brings the normal rate back")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.ATTENDED_SLEEP_USEC, "normal rate restored")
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


func test_a_long_open_request_keeps_the_attended_rate_for_as_long_as_it_is_open() -> void:
	# Deadline-less requests (records.index, loadcheck.start, timeout -1) stay open until answered or cancelled.
	var governor: IdleGovernor = IdleGovernor.new()
	governor.update(false, false, true, false)
	governor.note_requests(true)
	for frame: int in 600:
		governor.note_requests(true)
		if governor.current_sleep_usec() != IdleGovernor.ATTENDED_SLEEP_USEC:
			check(false, "frame %d fell back to the unattended sleep while a request was open" % frame)
			break
	check(governor.is_unattended(), "the mode stays unattended; only the sleep follows the open request")
	governor.note_requests(false)
	check_equal(governor.current_sleep_usec(), IdleGovernor.UNATTENDED_SLEEP_USEC, "answered or cancelled: long sleep again")
	_restore_engine()


func test_main_scene_feeds_the_governor_at_the_three_call_sites() -> void:
	# main.gd is a scene script that needs a window; this pins its wiring by source (the headless smoke tests in
	# tools/run_tests.py exercise it at run time).
	var source: String = FileAccess.get_file_as_string("res://src/main.gd")
	check_contains(source, "get_window().focus_entered.connect(_update_idle)", "focus-in wakes the window at once")
	check_contains(source, "_idle.workshop_watching(get_window().visible, get_window().has_focus())", "Workshop poll gate")
	check_contains(source, "_idle.note_requests(_client.pending_count() > 0)", "open requests keep the loop rate, once per frame")
	check_contains(source, "_idle.update(window.has_focus(), minimized, _game_active(), _client.pending_count() > 0)", "mode update inputs")
	var update_calls: int = source.count("_update_idle()") - 1 # the definition itself
	check(update_calls >= 2, "mode is re-chosen in _ready and in the 1 s block (found %d calls)" % update_calls)


func test_loop_wait_keeps_loops_one_sleep_apart_whatever_wakes_the_engine() -> void:
	var governor: IdleGovernor = IdleGovernor.new()
	governor.update(false, false, false, false)
	check_equal(governor.wait_usec(1000), 0, "no wait before the first loop")
	governor.loop_done(1000)
	check_equal(governor.wait_usec(1030), IdleGovernor.UNATTENDED_SLEEP_USEC - 30, "a loop 30 us later waits out the rest")
	check_equal(governor.wait_usec(1000 + IdleGovernor.UNATTENDED_SLEEP_USEC), 0, "a loop one sleep later waits for nothing")
	check_equal(governor.wait_usec(1000 + 3 * IdleGovernor.UNATTENDED_SLEEP_USEC), 0, "a late loop does not wait")
	governor.update(true, false, false, true)
	check_equal(governor.wait_usec(1030), IdleGovernor.ATTENDED_SLEEP_USEC - 30, "an open request keeps the short sleep")


func test_every_frame_is_drawn_until_the_shown_window_has_presented_its_first_frames() -> void:
	# PWL12 11-30: an unfocused window with no input stayed the engine's grey for 140 s (drawn_per_s 0.08): the frames
	# with the UI were drawn before the window reached the screen and low-processor mode never drew them again.
	var governor: IdleGovernor = IdleGovernor.new()
	governor.update(false, false, false, false)
	check(not OS.low_processor_usage_mode, "a new window draws every frame, unfocused or not")
	check(not governor.low_processor(), "not settled yet")
	governor.note_time(0, false, 0)
	governor.note_time(5000, false, 50)
	check(not OS.low_processor_usage_mode, "frames drawn while the window is not shown do not count")
	governor.note_time(5000, true, 50)
	governor.note_time(5000 + IdleGovernor.SETTLE_MSEC, true, 50 + IdleGovernor.SETTLE_FRAMES - 1)
	check(not OS.low_processor_usage_mode, "too few frames presented since the window was shown")
	governor.note_time(5000 + IdleGovernor.SETTLE_MSEC - 1 + 100, true, 50 + IdleGovernor.SETTLE_FRAMES)
	check(OS.low_processor_usage_mode, "enough frames over enough time: low-processor mode")
	check_equal(OS.low_processor_usage_mode_sleep_usec, IdleGovernor.UNATTENDED_SLEEP_USEC, "with the unattended sleep")
	_restore_engine()


func test_focus_visibility_and_resize_draw_every_frame_for_a_moment() -> void:
	var governor: IdleGovernor = _settled()
	governor.update(false, false, false, false)
	check(OS.low_processor_usage_mode, "settled and idle")
	governor.wake(10000)
	check(not OS.low_processor_usage_mode, "woken: every frame drawn")
	governor.note_time(10000 + IdleGovernor.WAKE_MSEC - 1, true, 500)
	check(not OS.low_processor_usage_mode, "still within the wake")
	governor.note_time(10000 + IdleGovernor.WAKE_MSEC, true, 520)
	check(OS.low_processor_usage_mode, "the wake ends")
	governor.note_time(20000)
	check(OS.low_processor_usage_mode, "a call without a frame count leaves the drawing state alone")
	_restore_engine()


func test_main_scene_settles_the_governor_on_the_shown_window() -> void:
	var source: String = FileAccess.get_file_as_string("res://src/main.gd")
	check_contains(source, "_idle.watch_window(get_window())", "focus, visibility and size changes wake the window")
	check_contains(source, "_idle.note_time(now_msec, get_window().visible and get_window().mode != Window.MODE_MINIMIZED, Engine.get_frames_drawn())",
		"the shown state and the drawn frames reach the governor every frame")

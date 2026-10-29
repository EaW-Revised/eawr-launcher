extends LoadCheckTestCase
## Persisted service status and optional report timing; no launcher fingerprint logic.


func test_fresh_launcher_distinguishes_stale_history_from_not_run() -> void:
	_open()
	gate.select_profile("fixture")
	_answer(_latest_id(), {"report": null, "next_cursor": null, "status": "out_of_date", "chain_fingerprint": "a".repeat(64)})
	check_equal(gate.note, "out of date", "service history survives a fresh launcher model")
	check(gate.report.is_empty(), "stale diagnostics not reused")
	gate.select_profile("new-profile")
	_answer(_latest_id(), {"report": null, "next_cursor": null, "status": "not_run", "chain_fingerprint": "b".repeat(64)})
	check_equal(gate.note, "not run", "no service history is distinct")
	client.shutdown()


func test_explicit_not_run_overrides_session_seen_after_marker_corruption() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(_report())
	gate.select_profile("fixture")
	_answer(_latest_id(), {"report": null, "next_cursor": null, "status": "not_run"})
	check_equal(gate.note, "not run", "corrupt/missing service marker overrides local seen state")
	check(gate.report.is_empty(), "old report cleared")
	client.shutdown()


func test_unknown_status_tolerates_report_and_uses_legacy_fallback() -> void:
	_open()
	gate.select_profile("fixture")
	_answer(_latest_id(), {"report": _report(), "next_cursor": null, "status": "future_status"})
	check(not gate.report.is_empty(), "unknown enum value does not reject usable report")
	gate.select_profile("fixture")
	_answer(_latest_id(), {"report": null, "next_cursor": null, "status": "another_future_status"})
	check_equal(gate.note, "out of date", "unknown empty result keeps legacy seen logic")
	gate.select_profile("new-profile")
	_cached(null)
	check_equal(gate.note, "not run", "old service absent status keeps legacy no-history logic")
	client.shutdown()


func test_persisted_stale_state_runs_load_check_before_play() -> void:
	_open()
	gate.select_profile("fixture")
	_answer(_latest_id(), {"report": null, "next_cursor": null, "status": "out_of_date"})
	var launches: Array[bool] = []
	gate.finished.connect(func(play: bool) -> void: launches.append(play))
	gate.prepare_play()
	_answer(_latest_id(), {"report": null, "next_cursor": null, "status": "out_of_date"})
	check_equal(transport.sent.back()["method"], "loadcheck.start", "stale result forces a new real check")
	check(launches.is_empty() and gate.active, "no stale Play")
	client.shutdown()


func test_skip_play_cancels_running_check_and_ignores_late_result() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(null)
	var launches: Array[bool] = []
	gate.finished.connect(func(play: bool) -> void: launches.append(play))
	gate.prepare_play()
	_cached(null)
	var run_id: int = _latest_id()
	check(gate.can_skip_play(), "skip offered during Play check")
	gate.skip_play()
	check_equal(transport.sent.back()["method"], "loadcheck.cancel", "running helper cancelled")
	check_equal(launches, [true], "skip launches once")
	_answer(run_id, {"report": _report()})
	check_equal(launches, [true], "late result cannot launch again")
	check(not gate.active and not gate.can_skip_play(), "skip releases check")
	client.shutdown()


func test_skip_respects_download_blocker_and_manual_checks() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(null)
	gate.run()
	var run_id: int = _latest_id()
	check(not gate.can_skip_play(), "manual check cannot initiate Play")
	gate.cancel()
	_answer(run_id, {})
	gate.prepare_play()
	gate.play_blocker = func() -> String: return "Steam download in progress"
	var launches: Array[bool] = []
	gate.finished.connect(func(play: bool) -> void: launches.append(play))
	gate.skip_play()
	check(not launches.has(true), "skip cannot bypass a download")
	client.shutdown()


func test_report_duration_is_optional_and_requires_nonnegative_integer_ms() -> void:
	_open()
	gate.report = _report()
	check_equal(gate.duration_text(), "", "old report has no fabricated runtime")
	for value: Variant in [null, -1, 1.5, "123", true, INF, NAN, 9007199254740992.0]:
		gate.report["elapsed_ms"] = value
		check_equal(gate.duration_text(), "", "invalid runtime ignored")
	gate.report["elapsed_ms"] = 0
	check_equal(gate.duration_text(), "0 ms", "zero duration valid")
	gate.report["elapsed_ms"] = 1234.0
	check_equal(gate.duration_text(), "1234 ms", "JSON integral numeric representation valid")
	check_contains(gate.status(), "1234 ms", "duration in summary")
	client.shutdown()


func test_paged_current_result_keeps_original_run_duration() -> void:
	_open()
	gate.select_profile("fixture")
	var report: Dictionary = _report()
	report["elapsed_ms"] = 2345
	_answer(_latest_id(), {"report": report, "next_cursor": "page-two", "status": "current"})
	check(gate.active, "page still pending")
	_cached(_report())
	check_equal(gate.duration_text(), "2345 ms", "first page summary duration retained")
	check_equal(gate.groups.size(), 2, "diagnostic paging unchanged")
	client.shutdown()


func test_completed_report_duration_shows_in_details_and_status() -> void:
	_open()
	var manager: ManagerModel = ManagerModel.new(client)
	gate = manager.load_check
	gate.select_profile("fixture")
	_cached(null)
	gate.run()
	var report: Dictionary = _report()
	report["elapsed_ms"] = 3456
	_answer(_latest_id(), {"report": report})
	var scene: PackedScene = load("res://scenes/load_check.tscn")
	var view: LoadCheckView = scene.instantiate() as LoadCheckView
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(view)
	view.bind(manager)
	check_contains((view.get_node("%LoadCheckStatus") as Label).text, "3456 ms", "visible summary run time")
	check_contains((view.get_node("%LoadCheckText") as TextEdit).text, "Run time: 3456 ms", "copyable report details run time")
	view.free()
	client.shutdown()


func test_stale_status_blocks_contradictory_report_body_before_play() -> void:
	_open()
	var launches: Array[bool] = []
	gate.finished.connect(func(play: bool) -> void: launches.append(play))
	for state: String in ["out_of_date", "not_run"]:
		gate.select_profile("fixture")
		_cached(_report())
		gate.prepare_play()
		_answer(_latest_id(), {"report": _report(), "next_cursor": "must-not-follow", "status": state})
		check(launches.is_empty(), "contradictory stale body cannot authorize Play: " + state)
		check(gate.report.is_empty() and gate.groups.is_empty(), "stale body and diagnostics discarded")
		check_equal(transport.sent.back()["method"], "loadcheck.start", "fresh run required: " + state)
		_answer(_latest_id(), {"report": _report()})
		check_equal(launches, [true], "only the fresh completed check authorizes Play")
		launches.clear()
	client.shutdown()


func test_later_page_stale_status_discards_first_page_before_play() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(_report())
	var launches: Array[bool] = []
	gate.finished.connect(func(play: bool) -> void: launches.append(play))
	gate.prepare_play()
	_answer(_latest_id(), {"report": _report(), "next_cursor": "page-two", "status": "current"})
	_answer(_latest_id(), {"report": _report(), "next_cursor": null, "status": "out_of_date"})
	check(launches.is_empty(), "stale later page cannot reuse earlier current body")
	check(gate.report.is_empty() and gate.groups.is_empty(), "all accumulated stale report data discarded")
	check_equal(transport.sent.back()["method"], "loadcheck.start", "changed chain requires a fresh run")
	client.shutdown()

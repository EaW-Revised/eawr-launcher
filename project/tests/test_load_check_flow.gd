extends LoadCheckTestCase
## Load check model and view regressions from the launcher#7 review, with recorded 1.3 answers.


func _recorded_answers(file_name: String, method: String, occurrence: int = 0) -> Array[Dictionary]:
	# The s2c lines a real service recorded for the nth request of this method, in order.
	var answers: Array[Dictionary] = []
	var request_id: int = -1
	var seen: int = 0
	for line: String in FileAccess.get_file_as_string("res://tests/transcripts/" + file_name).split("\n", false):
		var entry: Dictionary = ManagerState.object(JSON.parse_string(line))
		var message: Dictionary = ManagerState.object(entry.get("msg"))
		if entry.get("dir") == "c2s" and message.get("method") == method:
			if seen == occurrence:
				request_id = int(str(message.get("id")))
			seen += 1
		elif entry.get("dir") == "s2c" and request_id > 0 and int(str(message.get("id", -1))) == request_id:
			answers.append(message)
	return answers


func _deliver(messages: Array[Dictionary]) -> void:
	var id: int = _latest_id()
	for message: Dictionary in messages:
		var live: Dictionary = message.duplicate(true)
		live["id"] = id
		transport.replies.append(JSON.stringify(live))
	client.poll()


func test_progress_events_refresh_only_the_status_not_the_manager() -> void:
	_open()
	var model: ManagerModel = ManagerModel.new(client)
	model.load_check.profile_id = "fixture"
	model.selected = {"id": "fixture"}
	var builds: Array[int] = [0]
	model.changed.connect(func() -> void: builds[0] += 1)
	var scene: PackedScene = load("res://scenes/load_check.tscn")
	var view: LoadCheckView = scene.instantiate() as LoadCheckView
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(view)
	view.bind(model)
	model.load_check.run()
	var running: int = _latest_id()
	var after_start: int = builds[0]
	for index: int in 20:
		transport.replies.append(JSON.stringify({"id": running, "event": "loadcheck.progress",
			"data": {"stage": "catalog", "done": index, "total": 20}}))
	client.poll()
	check_equal(builds[0], after_start, "progress lines do not rebuild the manager")
	check_contains((view.get_node("%LoadCheckStatus") as Label).text, "catalog 19/20", "status label follows progress")
	view.free()
	client.shutdown()


func test_deleting_the_last_profile_clears_the_load_check() -> void:
	_open()
	var model: ManagerModel = ManagerModel.new(client)
	model.selected = {"id": "fixture"}
	model.loaded = true
	model.load_check.profile_id = "fixture"
	model.load_check.report = _report(1, 1)
	model.load_check.last_run = "12:00"
	model.delete_profile()
	_answer(_latest_id(), {})
	check_equal(transport.sent.back()["method"], "profile.list", "list follows delete")
	var sent: int = transport.sent.size()
	_answer(_latest_id(), {"profiles": [], "next_cursor": null})
	check_equal(transport.sent.size(), sent, "no load check query for a missing profile")
	check(model.load_check.report.is_empty() and model.load_check.groups.is_empty(), "report cleared")
	check_equal(model.load_check.status(), "Load check: not run", "status no longer shows the deleted profile")
	check(model.load_check.profile_id.is_empty(), "no profile bound")
	client.shutdown()


func test_cancel_during_a_cached_result_query_keeps_the_cache() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(_report(1, 2))
	var launches: Array[bool] = []
	gate.finished.connect(func(launch: bool) -> void: launches.append(launch))
	gate.prepare_play()
	var query: int = _latest_id()
	gate.cancel()
	check_equal(launches, [false], "Cancel returns to the manager without launching")
	check(not gate.active and gate.note != "cancelled", "a query is not reported as a cancelled check")
	check_equal(int(str(gate.report.get("error_count"))), 1, "cached report kept")
	check_contains(gate.status(), "1 errors, 2 warnings", "cached totals still shown")
	_answer(query, {"report": _report(), "next_cursor": null})
	check_equal(int(str(gate.report.get("error_count"))), 1, "late answer to the abandoned query is ignored")
	check_equal(launches, [false], "late answer cannot launch")
	gate.run()
	_answer(_latest_id(), {"report": _report()})
	check_contains(gate.status(), "0 errors", "a later run is not treated as cancelled")
	client.shutdown()


func test_start_answer_without_a_report_is_an_error_not_a_rerun() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(null)
	gate.prepare_play()
	_cached(null)
	var sent: int = transport.sent.size()
	_answer(_latest_id(), {})
	check_equal(transport.sent.size(), sent, "no further engine pass")
	check(not gate.active, "check finished")
	check_contains(gate.note, "no load check report", "reported as an error")
	client.shutdown()


func test_recorded_answers_drive_the_load_check_model() -> void:
	_open()
	gate.select_profile("clean")
	_deliver(_recorded_answers("loadcheck_clean.jsonl", "loadcheck.result"))
	gate.run()
	var steps: Array[int] = []
	gate.progress.connect(func() -> void: steps.append(steps.size()))
	_deliver(_recorded_answers("loadcheck_clean.jsonl", "loadcheck.start"))
	check_equal(steps.size(), 2, "recorded progress events")
	check_equal(gate.stage, "complete", "last recorded stage")
	check(not gate.active, "recorded run finished")
	check_equal(gate.report.get("ok"), true, "recorded clean report installed")
	check_contains(gate.status(), "0 errors, 0 warnings", "recorded totals")
	gate.select_profile("changed")
	_deliver(_recorded_answers("loadcheck_changed.jsonl", "loadcheck.result"))
	var offers: Array[int] = []
	gate.confirmation_requested.connect(func() -> void: offers.append(offers.size()))
	gate.prepare_play()
	_deliver(_recorded_answers("loadcheck_changed.jsonl", "loadcheck.result"))
	_deliver(_recorded_answers("loadcheck_changed.jsonl", "loadcheck.start"))
	check_equal(offers.size(), 1, "recorded 0011 offers Play anyway")
	check_contains(gate.play_question, "chain changed during load check", "service message kept")
	gate.decline_play()
	gate.select_profile("diagnostic")
	_deliver(_recorded_answers("loadcheck_diagnostic.jsonl", "loadcheck.result"))
	gate.run()
	_deliver(_recorded_answers("loadcheck_diagnostic.jsonl", "loadcheck.start"))
	check_contains(gate.status(), "0 errors, 5 warnings", "recorded warning totals")
	check(not gate.groups.is_empty(), "recorded diagnostic groups kept")
	client.shutdown()


func test_switching_profile_mid_check_forgets_the_abandoned_request() -> void:
	_open()
	gate.select_profile("first")
	_cached(null)
	gate.run()
	var running: int = _latest_id()
	gate.select_profile("second")
	var cancel: Dictionary = transport.sent[transport.sent.size() - 2]
	check_equal(cancel["method"], "loadcheck.cancel", "the abandoned check is cancelled")
	check_equal(int(str(cancel["params"]["request"])), running, "cancel names the abandoned request")
	_cached(_report(0, 2))
	_answer(running, {"report": _report(3)})
	check_equal(int(str(gate.report.get("warning_count"))), 2, "late answer for the old profile is ignored")
	var launches: Array[bool] = []
	gate.finished.connect(func(launch: bool) -> void: launches.append(launch))
	gate.warnings_ready.connect(gate.continue_after_warnings)
	gate.prepare_play()
	_cached(_report(0, 2))
	check_equal(launches, [true], "PLAY with warnings continues on the new profile")
	gate.run()
	var started: int = _latest_id()
	gate.cancel()
	_answer(started, {"report": _report()})
	check(not gate.active and gate.note == "cancelled", "Cancel resolves instead of sticking at cancelling")
	client.shutdown()


func test_deleting_the_profile_mid_check_cancels_the_run() -> void:
	_open()
	gate.select_profile("first")
	_cached(null)
	gate.run()
	var running: int = _latest_id()
	gate.reset()
	var cancel: Dictionary = transport.sent.back()
	check_equal(cancel["method"], "loadcheck.cancel", "reset cancels the running check")
	check_equal(int(str(cancel["params"]["request"])), running, "cancel names the running request")
	check(not gate.active, "nothing left running")
	client.shutdown()


func test_reselecting_the_same_profile_keeps_the_running_check() -> void:
	_open()
	gate.select_profile("first")
	_cached(null)
	gate.run()
	var running: int = _latest_id()
	var sent: int = transport.sent.size()
	gate.select_profile("first")
	check_equal(transport.sent.size(), sent, "no request sent on Revert")
	check(gate.active and gate.note == "running", "the check is still running")
	transport.replies.append(JSON.stringify({"id": running, "event": "loadcheck.progress",
		"data": {"stage": "catalog", "done": 3, "total": 20}}))
	client.poll()
	check_contains(gate.status(), "catalog 3/20", "progress stays live")
	gate.cancel()
	check_equal(transport.sent.back()["method"], "loadcheck.cancel", "Cancel still reaches the running check")
	check_equal(int(str(transport.sent.back()["params"]["request"])), running, "Cancel names the running request")
	client.shutdown()

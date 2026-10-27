extends LoadCheckTestCase


func test_downloading_diagnostic_never_offers_play_anyway() -> void:
	_open()
	gate.profile_id = "fixture"
	var questions: Array[bool] = []
	var launches: Array[bool] = []
	gate.confirmation_requested.connect(func() -> void: questions.append(true))
	gate.finished.connect(func(launch: bool) -> void: launches.append(launch))
	gate.prepare_play()
	var report: Dictionary = _report(1)
	report["diagnostics"] = [{"code": "EAWR-MODS-0010", "severity": "error", "count": 1, "examples": ["synthetic layer"]}]
	_cached(report)
	check(questions.is_empty(), "download has no override question")
	check_contains(gate.note, "Steam is downloading", "clear reason")
	check(gate.play_question.is_empty(), "no stale Play anyway text")
	gate.confirm_play()
	check(not launches.has(true), "cannot confirm a download")
	client.shutdown()


func test_downloading_diagnostic_in_failure_data_has_no_override() -> void:
	_open()
	gate.profile_id = "fixture"
	var questions: Array[bool] = []
	gate.confirmation_requested.connect(func() -> void: questions.append(true))
	gate.prepare_play()
	transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {"code": "EAWR-MODS-SVC-0011",
		"message": "synthetic failure", "data": {"diagnostics": [{"code": "EAWR-MODS-0010"}]}}}))
	client.poll()
	check(questions.is_empty(), "failure does not override downloading")
	check_contains(gate.note, "Steam is downloading", "download is explained")
	client.shutdown()


func test_download_arriving_after_confirmation_prevents_launch() -> void:
	_open()
	gate.profile_id = "fixture"
	var blocker: Array[String] = [""]
	var launches: Array[bool] = []
	gate.play_blocker = func() -> String: return blocker[0]
	gate.finished.connect(func(launch: bool) -> void: launches.append(launch))
	gate.prepare_play()
	_cached(_report(1))
	check_contains(gate.play_question, "Play anyway", "ordinary error retains existing flow")
	blocker[0] = "Steam is downloading a synthetic layer."
	gate.confirm_play()
	check(not launches.has(true), "last confirmation checks current download state")
	check(gate.play_question.is_empty(), "old override cleared")
	client.shutdown()

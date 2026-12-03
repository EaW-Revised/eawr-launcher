extends OrderTestCase
## Recorded protocol sessions through the production client; no dependency decisions in the launcher.


func test_all_recorded_chain_checks_through_client() -> void:
	for case_name: String in ["clean", "warning", "accepted", "missing", "unknown"]:
		var path: String = "res://tests/transcripts/chain_check_%s.jsonl" % case_name
		var replay: ReplayTransport = ReplayTransport.from_file(path)
		var client: ModsServiceClient = ModsServiceClient.new(1)
		var checks: Array[Dictionary] = []
		client.response_received.connect(func(_id: int, method: String, result: Dictionary) -> void:
			if method == "chain.check":
				checks.append(result))
		check(not replay.is_draft, "recorded " + case_name)
		check(client.start(replay), "client starts")
		client.poll()
		check(client.has_capability("chain.check"), "1.2 capability")
		var text: String = FileAccess.get_file_as_string(path)
		for line: String in text.split("\n", false):
			var entry: Dictionary = ManagerModel.object(JSON.parse_string(line))
			var message: Dictionary = ManagerModel.object(entry.get("msg"))
			var method: String = str(message.get("method", ""))
			if entry.get("dir") != "c2s" or method in ["hello", "shutdown"]:
				continue
			check(client.request(method, ManagerModel.object(message.get("params"))) > 0, "request " + method)
			client.poll()
		check_equal(checks.size(), 1, "one check response")
		if not checks.is_empty():
			check_equal(checks[0], _check_result(case_name), "unchanged recorded response")
			var gate: PlayerOrderCheck = PlayerOrderCheck.new()
			gate.read(checks[0])
			check_equal(checks[0].get("launchable"), case_name in ["clean", "accepted"], "service verdict")
			if case_name in ["missing", "unknown"]:
				check(not gate.can_accept(), "diagnostics cannot be accepted")
				gate.accept()
				check_equal(gate.params({"layers": []})["accepted_warnings"], [], "no diagnostic code accepted")
				check_contains(gate.note, "required layer is", "diagnostic displayed")
		client.shutdown()
		check(replay.is_finished() and replay.last_error().is_empty(), "complete session: " + replay.last_error())


func test_diagnostics_block_warning_acceptance_even_with_same_code() -> void:
	var gate: PlayerOrderCheck = PlayerOrderCheck.new()
	var result: Dictionary = _check_result("warning")
	result["diagnostics"] = _check_result("missing")["diagnostics"]
	gate.read(result)
	check(not gate.can_accept(), "blocking diagnostic prevents acceptance")
	gate.accept()
	check_equal(gate.params({})["accepted_warnings"], [], "accept is guarded")
	check_contains(gate.note, "declared order requires", "warning displayed")
	check_contains(gate.note, "required layer is absent", "diagnostic displayed beside warning")


func test_checked_player_order_plays_without_unchecked_confirmation() -> void:
	var profile: Dictionary = _player_profile()
	profile["layers"] = _result(4)["layers"]
	_draft_profile(profile)
	_check_response(20, "clean")
	var boot: Array[Dictionary] = []
	_discovery(boot)
	_add(boot, "profile.list", {}, 6)
	_add(boot, "profile.load", {"id": "fixture"}, 7)
	var params: Dictionary = {"layers": [{"key": "mods:Leaf"}, {"key": "mods:Parent"}], "accepted_warnings": []}
	_add(boot, "chain.check", params, 20)
	var plan: Array[Dictionary] = []
	_add(plan, "chain.check", params, 20)
	_add(plan, "profile.save", {"profile": profile}, 5)
	var model: ManagerModel = _open(plan, true, false, 4, boot)
	var played: Array[Dictionary] = []
	model.play_requested.connect(func(saved: Dictionary, _root: String) -> void: played.append(saved))
	check(model.can_play() and not model.order_check.unchecked, "1.2 player order is checked")
	var screen: ManagerScreen = _screen(model)
	var play: Button = screen.get_node("%Play") as Button
	play.pressed.emit()
	_pump(model)
	var dialog: ConfirmationDialog = screen.get_node("%UncheckedOrderDialog") as ConfirmationDialog
	check(not dialog.visible, "checked order needs no unchecked confirmation")
	check_equal(played.size(), 1, "Play saves and launches checked order")
	screen.free()
	_finish(model)

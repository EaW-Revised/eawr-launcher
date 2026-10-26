extends TestCase
## Presentation regressions plus unchanged recorded protocol 1.3 sessions.

class ControlledTransport extends ServiceTransport:
	var sent: Array[Dictionary] = []
	var replies: PackedStringArray = PackedStringArray()
	var opened: bool = false

	func open() -> bool:
		opened = true
		return true

	func send_line(line: String) -> bool:
		var message: Dictionary = ManagerState.object(JSON.parse_string(line))
		sent.append(message)
		return true

	func read_lines() -> PackedStringArray:
		var result: PackedStringArray = replies
		replies = PackedStringArray()
		return result

	func is_open() -> bool:
		return opened

	func close() -> void:
		opened = false

var transport: ControlledTransport = ControlledTransport.new()
var client: ModsServiceClient = ModsServiceClient.new()
var gate: LoadCheckModel


func _open(capable: bool = true) -> void:
	check(client.start(transport), "transport starts")
	_answer(1, {"protocol": {"major": 1, "minor": 3 if capable else 2},
		"service_version": "0.0.0", "engine_build": "0.0.0+test", "game_release": "0.0.0",
		"capabilities": ["loadcheck.start", "loadcheck.result", "loadcheck.cancel", "profile.save"] if capable else ["profile.save"]})
	gate = LoadCheckModel.new(client)


func _answer(id: int, result: Dictionary) -> void:
	transport.replies.append(JSON.stringify({"id": id, "result": result}))
	client.poll()


func _latest_id() -> int:
	return int(str(transport.sent.back()["id"]))


func _cached(report: Variant, cursor: Variant = null) -> void:
	_answer(_latest_id(), {"report": report, "next_cursor": cursor})


func _report(errors: int = 0, warnings: int = 0) -> Dictionary:
	return {"scope": "space-skirmish", "stage": "units" if errors > 0 else "identity",
		"ok": errors == 0, "error_count": errors, "warning_count": warnings,
		"content_code": "ABCDEFGHIJ", "requirements": [{"kind": "foc", "key": "", "satisfied": true}],
		"diagnostics": [{"code": "SYNTHETIC-CODE", "severity": "error" if errors > 0 else "warning",
			"count": 12, "examples": ["one", "two", "three", "four"]}]}


func test_current_cache_skips_run_and_stale_cache_runs_before_play() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(null)
	check_contains(gate.status(), "not run", "no prior report")
	var launches: Array[bool] = []
	gate.finished.connect(func(launch: bool) -> void: launches.append(launch))
	gate.prepare_play()
	_cached(null)
	check_equal(transport.sent.back()["method"], "loadcheck.start", "cache miss starts check")
	check(gate.active, "check remains asynchronous")
	var count: int = transport.sent.size()
	gate.run()
	check_equal(transport.sent.size(), count, "one check at a time")
	_answer(_latest_id(), {"report": _report()})
	check_equal(launches, [true], "clean check launches")
	check_contains(gate.status(), "0 errors, 0 warnings", "service totals")
	gate.prepare_play()
	_cached(_report())
	check_equal(launches, [true, true], "current cache launches directly")
	gate.select_profile("fixture")
	_cached(null)
	check_contains(gate.status(), "out of date", "changed chain invalidates report")
	client.shutdown()


func test_paging_preserves_groups_and_errors_require_player_choice() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(_report(2), "page-two")
	check(gate.active, "next page pending")
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("cursor"), "page-two", "opaque cursor")
	_cached(_report(2))
	check_equal(gate.groups.size(), 2, "all groups retained")
	var confirmations: Array[bool] = []
	var launches: Array[bool] = []
	gate.confirmation_requested.connect(func() -> void: confirmations.append(true))
	gate.finished.connect(func(launch: bool) -> void: launches.append(launch))
	gate.prepare_play()
	_cached(_report(2))
	check_equal(confirmations.size(), 1, "error confirmation")
	check(launches.is_empty(), "errors wait for player")
	gate.confirm_play()
	check_equal(launches, [true], "player may override errors")
	client.shutdown()


func test_progress_no_watchdog_and_cancel_never_launches() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(null)
	gate.prepare_play()
	_cached(null)
	var running: int = _latest_id()
	transport.replies.append(JSON.stringify({"id": running, "event": "loadcheck.progress",
		"data": {"stage": "catalog", "done": 3, "total": 40}}))
	client.poll()
	check_contains(gate.status(), "catalog 3/40", "stage progress")
	client.clock = func() -> int: return 999999999999
	client.poll()
	check(gate.active and client.pending_count() == 1, "silent worker remains cancellable without deadline")
	gate.cancel()
	check_equal(int(str(ManagerState.object(transport.sent.back()["params"]).get("request"))), running, "cancel targets start id")
	_answer(_latest_id(), {"cancelled": true})
	transport.replies.append(JSON.stringify({"id": running, "error": {"code": "EAWR-MODS-SVC-0009", "message": "cancelled"}}))
	client.poll()
	check_equal(gate.note, "cancelled", "neutral cancellation")
	check(not gate.active, "manager unlocked")
	gate.confirm_play()
	check(gate.report.is_empty(), "no partial report installed")
	client.shutdown()


func test_warning_notice_continues_and_can_be_cancelled() -> void:
	_open()
	gate.select_profile("fixture")
	_cached(null)
	var launches: Array[bool] = []
	gate.finished.connect(func(launch: bool) -> void: launches.append(launch))
	gate.prepare_play()
	_cached(_report(0, 3))
	check_contains(gate.status(), "3 warnings", "warnings shown before continuing")
	check(gate.active, "Cancel available during notice")
	gate.continue_after_warnings()
	check_equal(launches, [true], "warnings auto continue")
	gate.prepare_play()
	_cached(_report(0, 3))
	gate.cancel()
	gate.continue_after_warnings()
	check_equal(launches, [true, false], "Cancel suppresses delayed launch")
	gate.prepare_play()
	_cached(_report(2))
	gate.continue_after_warnings()
	check_equal(launches, [true, false], "old warning timer cannot accept later errors")
	gate.decline_play()
	client.shutdown()


func test_legacy_service_hides_controls_and_play_has_no_check() -> void:
	_open(false)
	var model: ManagerModel = ManagerModel.new(client)
	model.selected = {"id": "fixture", "layers": []}
	model.game = {"root": "synthetic-game"}
	model.loaded = true
	model.selected_status = "ok"
	model.selected_launchable = true
	var launches: Array[bool] = []
	model.play_requested.connect(func(_profile: Dictionary, _root: String) -> void: launches.append(true))
	model.save_launch("front-end", "safe", 120, true)
	_answer(_latest_id(), {"profile": model.selected})
	check_equal(launches, [true], "legacy launch unchanged")
	var scene: PackedScene = load("res://scenes/manager.tscn")
	var screen: ManagerScreen = scene.instantiate() as ManagerScreen
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(screen)
	screen.bind(model)
	var view: LoadCheckView = screen.get_node("%LoadCheck") as LoadCheckView
	check(not view.visible, "legacy service has no load check UI")
	screen.free()
	client.shutdown()


func test_manager_play_checks_saved_profile_and_details_are_copyable() -> void:
	_open()
	var model: ManagerModel = ManagerModel.new(client)
	model.selected = {"id": "fixture", "layers": []}
	model.game = {"root": "synthetic-game"}
	model.loaded = true
	model.selected_status = "ok"
	model.selected_launchable = true
	model.load_check.profile_id = "fixture"
	model.save_launch("front-end", "safe", 120, true)
	_answer(_latest_id(), {"profile": model.selected})
	check_equal(transport.sent.back()["method"], "loadcheck.result", "PLAY checks service cache after save")
	_answer(_latest_id(), {"report": _report(1), "next_cursor": null})
	var scene: PackedScene = load("res://scenes/load_check.tscn")
	var view: LoadCheckView = scene.instantiate() as LoadCheckView
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(view)
	view.bind(model)
	var code: LineEdit = view.get_node("%ContentCode") as LineEdit
	var details: TextEdit = view.get_node("%LoadCheckText") as TextEdit
	check_equal(code.text, "ABCDEFGHIJ", "copyable service content code")
	check(not code.editable and code.selecting_enabled, "content code read only and selectable")
	check_contains(details.text, "SYNTHETIC-CODE (12)", "grouped code count")
	check_contains(details.text, "needs FoC", "requirements visible")
	check(not details.text.contains("four"), "at most three examples")
	view.free()
	client.shutdown()


func test_failure_codes_are_local_to_load_check_and_cancel_race_is_neutral() -> void:
	_open()
	var model: ManagerModel = ManagerModel.new(client)
	model.load_check.profile_id = "fixture"
	for code: String in ["0010", "0011", "0009"]:
		model.load_check.run()
		transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {
			"code": "EAWR-MODS-SVC-" + code, "message": "synthetic failure",
			"data": {"diagnostics": [{"code": "HELPER", "count": 1, "examples": ["helper failed"]}]}}}))
		client.poll()
		check(model.banner.is_empty(), "load check errors do not enter manager error handler")
		check(not model.busy, "failure unlocks manager")
		check_contains(model.load_check.note, "already running" if code == "0010" else (
			"cancelled" if code == "0009" else "0011"), "friendly failure code")
	model.load_check.run()
	var running: int = _latest_id()
	model.load_check.cancel()
	_answer(running, {"report": _report()})
	_answer(_latest_id(), {"cancelled": false})
	check_contains(model.load_check.status(), "cancelled", "successful completion racing Cancel stays neutral")
	client.shutdown()


func test_controller_focus_reaches_run_details_and_cancel() -> void:
	_open()
	var model: ManagerModel = ManagerModel.new(client)
	model.loaded = true
	model.game = {"root": "synthetic-game"}
	model.selected = {"id": "fixture", "layers": []}
	model.load_check.profile_id = "fixture"
	model.load_check.report = _report()
	var scene: PackedScene = load("res://scenes/manager.tscn")
	var screen: ManagerScreen = scene.instantiate() as ManagerScreen
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(screen)
	screen.bind(model)
	var view: LoadCheckView = screen.get_node("%LoadCheck") as LoadCheckView
	var run_button: Button = view.get_node("%RunLoadCheck") as Button
	var cancel_button: Button = view.get_node("%CancelLoadCheck") as Button
	var details: Button = view.get_node("%LoadCheckDetails") as Button
	var save: Button = screen.get_node("%SaveLaunch") as Button
	check_equal(save.get_node(save.focus_next), run_button, "Tab reaches Run")
	check_equal(run_button.get_node(run_button.focus_neighbor_bottom), details, "controller reaches Details")
	run_button.grab_focus()
	run_button.pressed.emit()
	check_equal(view.get_viewport().gui_get_focus_owner(), cancel_button, "focus follows asynchronous Run to Cancel")
	check(not cancel_button.disabled, "Cancel remains enabled while manager edits are locked")
	screen.free()
	client.shutdown()


func test_internal_failure_during_play_is_advisory_with_return_focused() -> void:
	_open()
	var model: ManagerModel = ManagerModel.new(client)
	gate = model.load_check
	gate.profile_id = "fixture"
	var scene: PackedScene = load("res://scenes/load_check.tscn")
	var view: LoadCheckView = scene.instantiate() as LoadCheckView
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(view)
	view.bind(model)
	var dialog: ConfirmationDialog = view.get_node("%LoadCheckPlayDialog") as ConfirmationDialog
	var outcomes: Array[bool] = []
	gate.finished.connect(func(launch: bool) -> void: outcomes.append(launch))
	for code: String in ["EAWR-MODS-SVC-0010", "EAWR-MODS-SVC-0009", "EAWR-MODS-SVC-0011"]:
		gate.prepare_play()
		_cached(null)
		transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {"code": code, "message": "helper missing"}}))
		client.poll()
		check_equal(dialog.visible, code.ends_with("0011"), "only internal error offers override")
	check(outcomes.is_empty(), "failure never launches automatically")
	check_contains(dialog.dialog_text, "could not run (helper missing). Play anyway?", "internal failure explained")
	check(dialog.get_cancel_button().has_focus(), "default is back to manager in the dialog viewport")
	dialog.canceled.emit()
	dialog.hide()
	check_equal(outcomes, [false], "player can return to manager")
	gate.prepare_play()
	_cached(null)
	transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {"code": "EAWR-MODS-SVC-0011", "message": "helper missing"}}))
	client.poll()
	dialog.confirmed.emit()
	check_equal(outcomes, [false, true], "player may play after helper failure")
	view.free()
	client.shutdown()


func test_loadcheck_transcripts_through_production_client() -> void:
	for file_name: String in DirAccess.get_files_at("res://tests/transcripts"):
		if not file_name.begins_with("loadcheck_") or not file_name.ends_with(".jsonl"):
			continue
		var path: String = "res://tests/transcripts/" + file_name
		var replay: ReplayTransport = ReplayTransport.from_file(path)
		check(not replay.is_draft, "load check session is recorded: " + file_name)
		var service: ModsServiceClient = ModsServiceClient.new()
		check(service.start(replay), "transcript opens " + file_name)
		service.poll()
		var request_ids: Dictionary = {}
		for line: String in FileAccess.get_file_as_string(path).split("\n", false):
			var entry: Dictionary = ManagerState.object(JSON.parse_string(line))
			var message: Dictionary = ManagerState.object(entry.get("msg"))
			var method: String = str(message.get("method", ""))
			if entry.get("dir") != "c2s" or method in ["hello", "shutdown"]:
				continue
			var params: Dictionary = ManagerState.object(message.get("params")).duplicate(true)
			if method == "loadcheck.cancel":
				params["request"] = request_ids.get(int(str(params.get("request"))), -1)
			var request_id: int = service.request(method, params, -1)
			request_ids[int(str(message.get("id")))] = request_id
			check(request_id > 0, "request " + method)
			service.poll()
		service.shutdown()
		check(replay.is_finished() and replay.last_error().is_empty(), file_name + ": " + replay.last_error())

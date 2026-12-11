extends LoadCheckTestCase
## Simple mode has no Load check tab: a check that holds up Play reports in a dialog (game#10294).


func test_a_running_check_for_play_shows_progress_and_can_be_skipped() -> void:
	_open()
	var model: ManagerModel = ManagerModel.new(client)
	var dialog: PlayCheckDialog = _dialog(model)
	var launches: Array[bool] = []
	model.load_check.finished.connect(func(launch: bool) -> void: launches.append(launch))
	model.load_check.select_profile("fixture")
	_answer(_latest_id(), {"status": "not_run"})
	model.load_check.prepare_play()
	check(not dialog.visible, "reading the cached result shows nothing")
	_answer(_latest_id(), {"status": "not_run"})
	check(dialog.visible, "the run is shown")
	check_contains(dialog.dialog_text, "Load check: running", "with its status")
	dialog.confirmed.emit()
	check_equal(launches, [true], "Skip and Play launches")
	dialog.free()
	client.shutdown()


func test_a_blocked_play_says_why() -> void:
	_open()
	var model: ManagerModel = ManagerModel.new(client)
	var dialog: PlayCheckDialog = _dialog(model)
	model.load_check.profile_id = "fixture"
	model.load_check.play_blocker = func() -> String: return "Steam is still downloading."
	model.load_check.prepare_play()
	check(dialog.visible, "a dialog opens")
	check_equal(dialog.dialog_text, "Steam is still downloading.", "with the reason")
	check(not dialog.get_cancel_button().visible, "only Close")
	check_contains(PlayCheckDialog.findings([{"code": "X-1", "count": 2, "severity": "error", "examples": ["a.xml"]}]),
		"X-1 (2) - error\n  a.xml", "the question can list what was found")
	dialog.free()
	client.shutdown()


func _dialog(model: ManagerModel) -> PlayCheckDialog:
	var dialog: PlayCheckDialog = PlayCheckDialog.new()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(dialog)
	model.names.set_setting(AdvancedMode.SETTING, false)
	dialog.bind(model)
	return dialog

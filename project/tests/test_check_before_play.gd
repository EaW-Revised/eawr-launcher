extends LoadCheckTestCase
## The per-launcher "Check mods before playing" setting (default OFF; opt-in).

const SETTINGS: String = "user://test-check-before-play.json"


func _clean() -> void:
	DirAccess.remove_absolute(SETTINGS)


## `check_on` false leaves the setting unsaved, i.e. the default.
func _model(order_source: String = "chain", check_on: bool = true) -> ManagerModel:
	_clean()
	_open()
	var names: LayerNames = LayerNames.new(SETTINGS)
	if check_on:
		names.set_check_mods_before_playing(true)
	var model: ManagerModel = ManagerModel.new(client, names)
	model.selected = {"id": "fixture", "layers": [], "order_source": order_source}
	model.game = {"root": "synthetic-game"}
	model.loaded = true
	model.selected_status = "ok"
	model.selected_launchable = true
	model.load_check.profile_id = "fixture"
	return model


func _methods() -> Array[String]:
	var methods: Array[String] = []
	for message: Dictionary in transport.sent:
		methods.append(str(message.get("method", "")))
	return methods


func test_default_is_off_and_toggle_persists_across_restart() -> void:
	_clean()
	var names: LayerNames = LayerNames.new(SETTINGS)
	check(not names.check_mods_before_playing(), "missing value means off")
	check(names.set_check_mods_before_playing(true), "on saved")
	check(LayerNames.new(SETTINGS).check_mods_before_playing(), "saved true stays on after restart")
	check(names.set_check_mods_before_playing(false), "off saved")
	check(not LayerNames.new(SETTINGS).check_mods_before_playing(), "off survives restart")
	for malformed: String in ["\"nope\"", "1", "null", "\"true\""]:
		var file: FileAccess = FileAccess.open(SETTINGS, FileAccess.WRITE)
		file.store_string("{\"check_mods_before_playing\": %s}" % malformed)
		file.close()
		check(not LayerNames.new(SETTINGS).check_mods_before_playing(), "malformed value %s means off" % malformed)
	var empty: FileAccess = FileAccess.open(SETTINGS, FileAccess.WRITE)
	empty.store_string("{}")
	empty.close()
	check(not LayerNames.new(SETTINGS).check_mods_before_playing(), "document without the key means off")
	_clean()


func test_default_play_does_not_start_the_load_check_or_prompt() -> void:
	var model: ManagerModel = _model("player", false)
	model.order_check.unchecked = true
	var asked: Array[bool] = []
	var launches: Array[bool] = []
	model.unchecked_play_requested.connect(func(_profile: Dictionary) -> void: asked.append(true))
	model.play_requested.connect(func(_profile: Dictionary, _root: String) -> void: launches.append(true))
	model.save_launch(120, true)
	check(asked.is_empty(), "default: no unchecked-order prompt")
	check_equal(transport.sent.back()["method"], "profile.save", "default: Play goes straight to save")
	_answer(_latest_id(), {"profile": model.selected})
	check_equal(launches, [true], "default: Play launches directly")
	check(not _methods().any(func(method: String) -> bool: return method.begins_with("loadcheck.")), "default: no loadcheck request: %s" % [_methods()])
	check(not model.load_check.active, "default: no check running")
	client.shutdown()
	_clean()


func test_setting_keeps_other_launcher_settings() -> void:
	_clean()
	var names: LayerNames = LayerNames.new(SETTINGS)
	check(names.remember_launched_profile("p1"), "profile remembered")
	check(names.set_check_mods_before_playing(false), "off saved")
	check_equal(LayerNames.new(SETTINGS).last_launched_profile(), "p1", "other settings kept")
	_clean()


func test_on_runs_the_load_check_before_launching() -> void:
	var model: ManagerModel = _model()
	var launches: Array[bool] = []
	model.play_requested.connect(func(_profile: Dictionary, _root: String) -> void: launches.append(true))
	model.save_launch(120, true)
	_answer(_latest_id(), {"profile": model.selected})
	check_equal(transport.sent.back()["method"], "loadcheck.result", "check requested")
	check(launches.is_empty(), "no launch before the check")
	check(model.load_check.active, "check running")
	model.load_check.decline_play()
	client.shutdown()
	_clean()


func test_off_launches_without_a_check_request() -> void:
	var model: ManagerModel = _model()
	check(model.names.set_check_mods_before_playing(false), "off saved")
	var launches: Array[bool] = []
	model.play_requested.connect(func(_profile: Dictionary, _root: String) -> void: launches.append(true))
	model.save_launch(120, true)
	_answer(_latest_id(), {"profile": model.selected})
	check_equal(launches, [true], "Play launches directly")
	check(not _methods().any(func(method: String) -> bool: return method.begins_with("loadcheck.")), "no check request: %s" % [_methods()])
	check(not model.load_check.active, "no check running")
	client.shutdown()
	_clean()


func test_skip_and_play_still_works_when_on() -> void:
	var model: ManagerModel = _model()
	var launches: Array[bool] = []
	model.play_requested.connect(func(_profile: Dictionary, _root: String) -> void: launches.append(true))
	model.save_launch(120, true)
	_answer(_latest_id(), {"profile": model.selected})
	_cached(null)
	check(model.load_check.can_skip_play(), "skip offered while checking")
	model.load_check.skip_play()
	check_equal(launches, [true], "skip launches")
	client.shutdown()
	_clean()


func test_confirmed_play_keeps_launch_arguments() -> void:
	var model: ManagerModel = _model("player")
	model.order_check.unchecked = true
	var queued: Array[Dictionary] = []
	var launched: Array[String] = []
	model.unchecked_play_requested.connect(func(profile: Dictionary) -> void: queued.append(profile))
	model.play_requested.connect(func(_profile: Dictionary, _root: String) -> void:
		launched.append(model.names.launch_arguments("fixture")), CONNECT_ONE_SHOT)
	model.save_launch(120, true, false, false, false, "", "", "--eawr-frame-diag")
	check_equal(model.names.launch_arguments("fixture"), "", "nothing saved before confirmation")
	check_equal(queued.size(), 1, "confirm unchecked order")
	model.play_unchecked(queued[0])
	check_equal(transport.sent.back()["method"], "profile.save", "confirmed Play saves the profile")
	_answer(_latest_id(), {"profile": model.selected})
	check(launched.is_empty(), "wait for the mod check")
	_cached(null)
	model.load_check.skip_play()
	check_equal(launched, ["--eawr-frame-diag"], "confirmed Play sees the saved arguments")
	client.shutdown()
	_clean()


func test_unchecked_order_confirmation_follows_the_setting() -> void:
	var model: ManagerModel = _model("player")
	model.order_check.unchecked = true
	var asked: Array[bool] = []
	var launches: Array[bool] = []
	model.unchecked_play_requested.connect(func(_profile: Dictionary) -> void: asked.append(true))
	model.play_requested.connect(func(_profile: Dictionary, _root: String) -> void: launches.append(true))
	model.save_launch(120, true)
	check_equal(asked, [true], "on: unchecked order asks first")
	check_equal(_methods().count("profile.save"), 0, "on: nothing saved before the answer")
	model.names.set_check_mods_before_playing(false)
	model.save_launch(120, true)
	check_equal(asked, [true], "off: no unchecked confirmation")
	check_equal(transport.sent.back()["method"], "profile.save", "off: goes straight to save")
	_answer(_latest_id(), {"profile": model.selected})
	check_equal(launches, [true], "off: launches")
	client.shutdown()
	_clean()


func test_options_checkbox_reflects_and_saves_the_setting() -> void:
	var model: ManagerModel = _model("chain", false)
	var scene_default: PackedScene = load("res://scenes/manager.tscn")
	var fresh: ManagerScreen = scene_default.instantiate() as ManagerScreen
	var root: SceneTree = Engine.get_main_loop() as SceneTree
	root.root.get_child(0).add_child(fresh)
	fresh.bind(model)
	check(not (fresh.get_node("%CheckBeforePlay") as CheckBox).button_pressed, "checkbox is unchecked by default")
	fresh.free()
	var scene: PackedScene = load("res://scenes/manager.tscn")
	var screen: ManagerScreen = scene.instantiate() as ManagerScreen
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(screen)
	screen.bind(model)
	var box: CheckBox = screen.get_node("%CheckBeforePlay") as CheckBox
	check_equal(box.text, "Check mods before playing", "label")
	check(not box.button_pressed, "reflects stored off")
	box.button_pressed = true
	check(LayerNames.new(SETTINGS).check_mods_before_playing(), "toggle on persisted")
	box.button_pressed = false
	check(not LayerNames.new(SETTINGS).check_mods_before_playing(), "toggle off persisted")
	screen.free()
	client.shutdown()
	_clean()


func test_off_selecting_a_profile_only_reads_the_cached_result() -> void:
	var model: ManagerModel = _model()
	model.names.set_check_mods_before_playing(false)
	var before: int = transport.sent.size()
	model.load_check.select_profile("other")
	var methods: Array[String] = _methods().slice(before)
	check_equal(methods, ["loadcheck.result"], "only the read-only cached lookup, never loadcheck.start")
	client.shutdown()
	_clean()


func _fail_latest(code: String) -> void:
	transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {
		"code": "EAWR-MODS-SVC-" + code, "message": "synthetic failure",
		"data": {"diagnostics": [{"code": "HELPER", "count": 1, "examples": ["helper failed"]}]}}}))
	client.poll()


func test_off_failed_cached_read_on_select_stays_silent() -> void:
	var model: ManagerModel = _model("chain", false)
	model.load_check.select_profile("other")
	check_equal(_methods().back(), "loadcheck.result", "select sent the read-only cached lookup")
	_fail_latest("0011")
	check_equal(model.load_check.note, "not run", "off: failed cached read leaves no error note")
	check(model.load_check.groups.is_empty(), "off: no diagnostics rows")
	check(not model.load_check.active, "off: not left active")
	check(model.banner.is_empty(), "off: no banner")
	check(not _methods().any(func(method: String) -> bool: return method == "loadcheck.start"), "off: never started a check")
	# Pressing the check button is the user's own request: its failure is still shown.
	model.load_check.run()
	_fail_latest("0011")
	check_contains(model.load_check.note, "synthetic failure", "user-started run still reports its failure")
	client.shutdown()
	_clean()


func test_on_failed_cached_read_still_reports() -> void:
	var model: ManagerModel = _model("chain", true)
	model.load_check.select_profile("other")
	_fail_latest("0011")
	check_contains(model.load_check.note, "synthetic failure", "on: failure shown as before")
	client.shutdown()
	_clean()

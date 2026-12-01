extends LoadCheckTestCase
## Issue 19: "Skip" on the load-check row launches once without the check. It cancels the running check (so the
## service finishes no report and caches nothing), reads no result afterwards, and the launch still goes through
## main's _play: the #73 missing-mod refusal and the #118 one-time mod notice apply as on any other Play.

const SETTINGS: String = "user://test-skip-load-check.json"
const NOTICE_SETTINGS: String = "user://test-skip-load-check-notice.json"
const ROOT: String = "synthetic-game"
const LAYER: Dictionary = {"key": "mods:Leaf", "root": "synthetic-mod"}

var _host: Node = null
var _notice_launches: Array[Array] = []


func _clean() -> void:
	DirAccess.remove_absolute(SETTINGS)
	DirAccess.remove_absolute(NOTICE_SETTINGS)


## A model with the check switched on, one installed mod layer, and Play started: the cached read found nothing,
## so the full check is running when this returns.
func _checking_model() -> ManagerModel:
	_clean()
	_open()
	var names: LayerNames = LayerNames.new(SETTINGS)
	names.set_check_mods_before_playing(true)
	var model: ManagerModel = ManagerModel.new(client, names)
	model.selected = {"id": "fixture", "layers": [], "order_source": "chain"}
	model.records = [{"key": "mods:Leaf", "name": "Leaf", "state": "installed", "kind": "mods-folder"}]
	model.game = {"root": ROOT}
	model.loaded = true
	model.selected_status = "ok"
	model.selected_launchable = true
	model.load_check.profile_id = "fixture"
	model.save_launch(120, true)
	# The saved profile comes back holding the mod layer (this fixture service has no chain methods to resolve it).
	var saved: Dictionary = model.selected.duplicate(true)
	saved["layers"] = [LAYER.duplicate()]
	_answer(_latest_id(), {"profile": saved})
	check_equal(str(transport.sent.back()["method"]), "loadcheck.result", "Play first reads the cached result")
	_cached(null)
	check_equal(str(transport.sent.back()["method"]), "loadcheck.start", "nothing cached: the check runs")
	check(model.load_check.can_skip_play(), "Skip is offered while the check runs")
	return model


## main.gd's _play with the real #118 notice; the notice's own launch is a stub, so nothing really starts.
func _main_for(model: ManagerModel) -> Control:
	_host = Node.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(_host)
	var notice: ModNotice = ModNotice.new()
	_host.add_child(notice)
	notice.setup(LayerNames.new(NOTICE_SETTINGS), func(profile: Dictionary, game_root: String) -> void:
		_notice_launches.append([profile, game_root]))
	var main: Control = (load("res://src/main.gd") as GDScript).new()
	main.set("_model", model)
	main.set("_mod_notice", notice)
	model.play_requested.connect(func(profile: Dictionary, game_root: String) -> void: main.call("_play", profile, game_root))
	return main


func _methods_since(start: int) -> Array[String]:
	var methods: Array[String] = []
	for message: Dictionary in transport.sent.slice(start):
		methods.append(str(message.get("method", "")))
	return methods


func test_skip_cancels_the_running_check_and_reads_no_result() -> void:
	var model: ManagerModel = _checking_model()
	var start_id: int = _latest_id()
	var launches: Array[Dictionary] = []
	model.play_requested.connect(func(profile: Dictionary, _root: String) -> void: launches.append(profile))
	var before: int = transport.sent.size()
	model.load_check.skip_play()
	check_equal(_methods_since(before), ["loadcheck.cancel"], "Skip sends only the cancel")
	var cancel: Dictionary = transport.sent.back()
	check_equal(int(str(ManagerState.object(cancel.get("params")).get("request"))), start_id, "the cancel names the running check")
	check_equal(launches.size(), 1, "Skip launches once")
	check(not model.load_check.active, "no check running after Skip")
	check(model.load_check.report.is_empty(), "no report kept from the skipped run")
	# The service's late answers for the abandoned run are ignored: no result read, no second launch.
	_answer(start_id, {"request": start_id})
	_answer(_latest_id(), {"cancelled": true})
	check_equal(_methods_since(before), ["loadcheck.cancel"], "no loadcheck.result after Skip")
	check_equal(launches.size(), 1, "still one launch")
	client.shutdown()
	_clean()


func test_skip_is_for_one_launch_the_next_play_checks_again() -> void:
	var model: ManagerModel = _checking_model()
	model.load_check.skip_play()
	model.selected["layers"] = []
	var before: int = transport.sent.size()
	model.save_launch(120, true)
	_answer(_latest_id(), {"profile": model.selected})
	check(_methods_since(before).has("loadcheck.result"), "the next Play asks for the check again: %s" % [_methods_since(before)])
	check(model.names.check_mods_before_playing(), "Skip does not switch the setting off")
	client.shutdown()
	_clean()


func test_skip_still_shows_the_one_time_mod_notice() -> void:
	var model: ManagerModel = _checking_model()
	var main: Control = _main_for(model)
	model.load_check.skip_play()
	var notice: ModNotice = _host.get_child(0) as ModNotice
	check(notice.visible, "#118: the first modded launch after Skip shows the notice")
	check_equal(_notice_launches.size(), 0, "and waits for I understand")
	check(not LayerNames.new(NOTICE_SETTINGS).mod_notice_seen(), "nothing stored before the answer")
	main.free()
	_host.free()
	client.shutdown()
	_clean()


func test_skip_with_a_mod_gone_missing_is_refused() -> void:
	var model: ManagerModel = _checking_model()
	var main: Control = _main_for(model)
	var launches: Array[Dictionary] = []
	model.play_requested.connect(func(profile: Dictionary, _root: String) -> void: launches.append(profile))
	model.records = [{"key": "mods:Leaf", "name": "Leaf", "state": "missing", "kind": "mods-folder"}]
	model.load_check.skip_play()
	check_equal(launches.size(), 0, "#73: Skip does not launch a profile with an enabled missing mod")
	check_contains(model.load_check.note, "is not installed", "the load-check row says which mod is missing")
	check(not (_host.get_child(0) as ModNotice).visible, "the notice is not shown for a refused launch")
	check_equal(_notice_launches.size(), 0, "nothing launches")
	# main's _play refuses on its own as well, whichever path reaches it.
	main.call("_play", model.selected, ROOT)
	check_contains(model.banner, "is not installed", "_play refuses the missing mod first")
	check(not (_host.get_child(0) as ModNotice).visible, "still no notice")
	main.free()
	_host.free()
	client.shutdown()
	_clean()

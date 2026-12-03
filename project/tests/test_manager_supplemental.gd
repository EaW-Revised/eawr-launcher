extends ManagerTestCase
## Supplemental launcher drafts for 1.1 branches not represented in the service recordings.
## They derive from the recorded shapes and always mark their replay metadata draft:true.


func test_fps_own_setting_zero_refresh_and_numeric_round_trip() -> void:
	for choice: Variant in [null, 0, -1, 72]:
		_draft_responses.clear()
		var profile: Dictionary = _profile()
		var launch: Dictionary = ManagerModel.object(profile.get("launch"))
		launch["frame_rate_limit"] = choice
		_draft_responses[5] = {"id": 5, "result": {"profile": profile}}
		var loaded: Dictionary = _response(7)
		ManagerModel.object(loaded.get("result"))["profile"] = profile
		_draft_responses[7] = loaded
		var plan: Array[Dictionary] = []
		_add(plan, "chain.resolve", _resolve_params(), 4)
		_add(plan, "profile.save", {"profile": profile}, 5)
		_list_load(plan)
		var model: ManagerModel = _open(plan, true)
		check(_transport.is_draft, "supplemental choices explicitly marked draft")
		var screen: ManagerScreen = _screen(model)
		var own: CheckBox = screen.get_node("%UseMyFPS") as CheckBox
		var fps: SpinBox = screen.get_node("%FPS") as SpinBox
		own.button_pressed = choice == null
		if choice != null:
			fps.value = float(str(choice))
		var save: Button = screen.get_node("%SaveLaunch") as Button
		save.pressed.emit()
		_pump(model)
		check_equal(ManagerModel.object(model.selected.get("launch")).get("frame_rate_limit"), choice if choice == null else float(str(choice)), "accepted FPS survives save/load")
		screen.free()
		screen = _screen(model)
		own = screen.get_node("%UseMyFPS") as CheckBox
		fps = screen.get_node("%FPS") as SpinBox
		check_equal(own.button_pressed, choice == null, "null has its own control on reload")
		check_equal(fps.editable, choice != null, "numeric editing follows own-setting control")
		if choice != null:
			check_equal(fps.value, float(str(choice)), "numeric zero/negative preserved on reload")
		screen.free()
		_finish(model)


func test_failed_save_domain_diagnostics_reach_banner() -> void:
	_draft_responses[5] = {"id": 5, "error": {"code": "EAWR-MODS-SVC-0005", "message": "invalid profile fields",
		"data": {"diagnostics": [{"code": "EAWR-MODS-0105", "message": "invalid frame rate limit"},
			{"code": "EAWR-MODS-0108", "message": "invalid launch arguments"}]}}}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": _profile()}, 5)
	var model: ManagerModel = _open(plan, true)
	model.save_launch(0, false, true)
	_pump(model)
	check(_transport.is_draft, "error.data shape supplement marked draft")
	var screen: ManagerScreen = _screen(model)
	var banner: Label = screen.get_node("%Banner") as Label
	check(banner.visible, "failed save shows banner")
	for text: String in ["invalid profile fields", "invalid frame rate limit", "invalid launch arguments"]:
		check_contains(banner.text, text, "whole-request and domain diagnostics retained")
	for text: String in ["EAWR-MODS-SVC-0005", "EAWR-MODS-0105", "EAWR-MODS-0108"]:
		check_contains(model.problem_copy, text, "codes kept in the Copy text")
		check(not banner.text.contains(text), "no code on screen (#98)")
	check(not model.busy, "error releases controls")
	screen.free()
	_finish(model)


func test_zero_one_three_playable_suggestions_and_aliases() -> void:
	for count: int in [0, 1, 3]:
		_draft_responses.clear()
		var records: Array[Dictionary] = []
		for index: int in count:
			var record: Dictionary = ManagerModel.rows(_result(3).get("records"))[0].duplicate(true)
			record["key"] = "mods:Playable%d" % index
			record["name"] = "Playable %d" % index
			record["role"] = "playable"
			record["alias"] = "My name" if index == 0 else null
			records.append(record)
		var parent: Dictionary = ManagerModel.rows(_result(15).get("records"))[0].duplicate(true)
		parent["role"] = "parent-only"
		records.append(parent)
		_draft_responses[3] = {"id": 3, "result": {"records": records, "warnings": [], "next_cursor": null}}
		var boot: Array[Dictionary] = []
		_add(boot, "mods.discover", {}, 3)
		_add(boot, "profile.list", {}, 9)
		var model: ManagerModel = _open([], false, false, 4, boot)
		check(_transport.is_draft, "playable supplement marked draft")
		check_equal(model.suggestions().size(), count, "only playable items (Unmodded FoC is built in)")
		if count > 0:
			check_equal(str(model.suggestions()[0]["name"]), "My name", "player alias preferred")
		if count > 1:
			check_equal(str(model.suggestions()[1]["name"]), "Playable 1", "null alias falls back to name")
		check(not model.suggestions().any(func(item: Dictionary) -> bool: return str(item["name"]) == "Unmodded FoC"), "Unmodded FoC is built in, never a suggestion")
		_finish(model)


func test_batch_creation_serializes_saves_and_reads_profile_pages() -> void:
	var first: Dictionary = _profile()
	first["layers"] = []
	var second: Dictionary = first.duplicate(true)
	second["id"] = "second"
	second["name"] = "Second"
	_draft_responses[5] = {"id": 5, "result": {"profile": first}}
	_draft_responses[17] = {"id": 17, "result": {"profile": second}}
	var first_page: Dictionary = _response(6)
	ManagerModel.object(first_page.get("result"))["next_cursor"] = "profile-page-2"
	_draft_responses[6] = first_page
	_draft_responses[16] = {"id": 16, "result": {"profiles": [{"id": "second", "name": "Second", "status": "ok"}], "next_cursor": null}}
	_draft_responses[18] = {"id": 18, "result": {"profile": second, "rows": [], "status": "ok"}}
	var plan: Array[Dictionary] = []
	_add(plan, "profile.save", {"profile": {"id": "fixture", "name": "Fixture", "layers": []}}, 5)
	_add(plan, "profile.save", {"profile": {"id": "second", "name": "Second", "layers": []}}, 17)
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.list", {"cursor": "profile-page-2"}, 16)
	_add(plan, "profile.load", {"id": "second"}, 18)
	var model: ManagerModel = _open(plan)
	var ids: Array[String] = ["fixture", "second"]
	model.profile_id_factory = func() -> String:
		var id: String = ids[0]
		ids.remove_at(0)
		return id
	model.create([{"name": "Fixture", "leaf": ""}, {"name": "Second", "leaf": ""}])
	_pump(model)
	check(_transport.is_draft, "profile cursor supplement marked draft")
	check_equal(model.user_profiles().size(), 2, "both pages appended")
	check_equal(str(model.selected.get("id")), "second", "last saved profile selected")
	check(model.can_play(), "unmodded profile ready after batch")
	_finish(model)


func test_last_launched_profile_selection_and_fallback() -> void:
	for scenario: Dictionary in [
		{"settings": "", "pick": "fixture"},
		{"settings": "{broken", "pick": "fixture"},
		{"settings": '{"last_launched_profile":"deleted"}', "pick": "fixture"},
		{"settings": '{"last_launched_profile":"second"}', "pick": "second"}]:
		_draft_responses.clear()
		var second: Dictionary = _profile()
		second["id"] = "second"
		second["name"] = "Renamed profile"
		second["layers"] = []
		_draft_responses[6] = {"id": 6, "result": {"profiles": [
			{"id": "fixture", "name": "Fixture"}, {"id": "second", "name": "Renamed profile"}], "next_cursor": null}}
		_draft_responses[18] = {"id": 18, "result": {"profile": second, "rows": [], "status": "ok"}}
		var boot: Array[Dictionary] = []
		_discovery(boot)
		_add(boot, "profile.list", {}, 6)
		if scenario["pick"] == "second":
			_add(boot, "profile.load", {"id": "second"}, 18)
		else:
			_add(boot, "profile.load", {"id": "fixture"}, 7)
			_add(boot, "chain.resolve", _resolve_params(), 4)
		var model: ManagerModel = _open([], false, false, 4, boot, str(scenario["settings"]))
		check_equal(str(model.selected.get("id")), str(scenario["pick"]), "saved ID or first profile selected")
		_finish(model)
	DirAccess.remove_absolute(NAMES_PATH)


func test_last_launched_profile_settings_preserve_other_values() -> void:
	DirAccess.remove_absolute(NAMES_PATH)
	var names: LayerNames = LayerNames.new(NAMES_PATH)
	check(names.rename("workshop:42", "Mine"), "existing setting saved")
	check(names.remember_launched_profile("second"), "launch ID saved")
	var restarted: LayerNames = LayerNames.new(NAMES_PATH)
	check_equal(restarted.last_launched_profile(), "second", "launch ID survives restart")
	check_equal(restarted.rename_of("workshop:42"), "Mine", "other settings preserved")
	DirAccess.remove_absolute(NAMES_PATH)


func test_accepted_stay_open_launch_remembers_profile() -> void:
	DirAccess.remove_absolute(NAMES_PATH)
	var action: String = "user://test-last-profile-action.json"
	var state: String = "user://test-last-profile-state.json"
	DirAccess.remove_absolute(action)
	DirAccess.remove_absolute(state)
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1), LayerNames.new(NAMES_PATH))
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop": action, "--eawr-launch-loop-stay-open": state})
	var main_script: GDScript = load("res://src/main.gd")
	var main: Control = main_script.new()
	main.set("_model", model)
	main.set("_launcher", launcher)
	main.call("_play", {"id": "second"}, "")
	check_equal(LayerNames.new(NAMES_PATH).last_launched_profile(), "second", "accepted handoff persists ID")
	main.call("_play", {"id": "rejected"}, "")
	check_equal(LayerNames.new(NAMES_PATH).last_launched_profile(), "second", "rejected handoff does not replace ID")
	main.free()
	DirAccess.remove_absolute(action)
	DirAccess.remove_absolute(NAMES_PATH)

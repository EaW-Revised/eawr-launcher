extends TestCase
## UI request sequences use unchanged response objects extracted from the recorded 1.1 contract.
## Requests are asserted strictly by ReplayTransport; no manager response shape is hand-written.

var _transport: ReplayTransport
var _recorded: Dictionary = {}


func test_recorded_discovery_pages_and_unknown_roles() -> void:
	var model: ManagerModel = _open([])
	check_equal(model.records.size(), 2, "all catalog pages retained")
	check_equal(str(model.records[0].get("kind")), "mods-folder", "real kind spelling")
	check_equal(model.suggestions().size(), 1, "unknown roles are not guessed playable")
	check(model.first_run, "empty recorded profile list opens first run")
	model.skip()
	check(not model.first_run, "skip opens main view")
	_finish(model)


func test_missing_game_diagnostics_and_disabled_creation() -> void:
	var model: ManagerModel = _open([], false, true)
	var screen: ManagerScreen = _screen(model)
	var game: Label = screen.get_node("%Game") as Label
	check_contains(game.text, "not found", "missing installation")
	check_contains(game.text, "EAWR-MODS-SVC-0012", "recorded diagnostic shown")
	var create: Button = screen.get_node("%Create") as Button
	check(create.disabled, "missing game disables creation")
	check(not model.can_play(), "missing game cannot play")
	screen.free()
	_finish(model)


func test_profile_rows_keep_saved_provenance_and_fixed_bases() -> void:
	var model: ManagerModel = _open([], true)
	check(model.can_play(), "loaded profile validated by resolver")
	check_equal(model.layer_rows, _result(7)["rows"], "saved rows kept exactly")
	var screen: ManagerScreen = _screen(model)
	var layers: Tree = screen.get_node("%Layers") as Tree
	var root: TreeItem = layers.get_root()
	check_equal(root.get_child_count(), 3, "one saved layer and two fixed bases")
	check_equal(root.get_child(0).get_text(1), "chain", "profile provenance uses order_source")
	check_equal(root.get_child(1).get_text(0), "Forces of Corruption", "fixed FoC")
	check_equal(root.get_child(2).get_text(0), "Empire at War", "fixed EaW")
	var fps: SpinBox = screen.get_node("%FPS") as SpinBox
	check_equal(fps.value, 0.0, "null override displays as default")
	screen.free()
	_finish(model)


func test_save_launch_revalidates_and_sends_null_default() -> void:
	var profile: Dictionary = _profile()
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": profile}, 5)
	_list_load(plan)
	var model: ManagerModel = _open(plan, true)
	model.save_launch("front-end", "safe", 0)
	_pump(model)
	check(model.banner.is_empty(), "strict request replay accepted null and saved layers")
	_finish(model)


func test_create_preserves_resolved_layers_and_uses_service_defaults() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": {"id": "fixture", "name": "Fixture", "layers": _result(4)["layers"]}}, 5)
	_list_load(plan)
	var model: ManagerModel = _open(plan)
	model.create([{"name": "Fixture", "leaf": "mods:Leaf"}])
	_pump(model)
	check_equal(model.selected, _profile(), "complete profile comes from service")
	check(model.can_play(), "accepted profile validated for Play")
	_finish(model)


func test_rename_and_copy_validate_before_sending_full_profile() -> void:
	for copy: bool in [false, true]:
		var plan: Array[Dictionary] = []
		var profile: Dictionary = _profile()
		profile["name"] = "Edited"
		_add(plan, "chain.resolve", _resolve_params(), 4)
		_add(plan, "profile.save", {"profile": profile}, 5)
		_list_load(plan)
		var model: ManagerModel = _open(plan, true)
		if copy:
			model.copy_profile("Edited")
		else:
			model.rename_profile("Edited")
		_pump(model)
		check(model.banner.is_empty(), "strict replay proves edit params and validation order")
		_finish(model)


func test_batch_failure_recovers_already_saved_profiles_and_diagnostics() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "profile.save", {"profile": {"id": "fixture", "name": "Fixture", "layers": []}}, 5)
	_add(plan, "chain.resolve", _resolve_params("mods:unknown"), 11)
	_list_load(plan)
	var model: ManagerModel = _open(plan)
	model.create([{"name": "Fixture", "leaf": ""}, {"name": "Blocked", "leaf": "mods:unknown"}])
	_pump(model)
	check_equal(model.profiles.size(), 1, "earlier service save remains listed")
	check(not model.first_run, "saved profile prevents duplicate first-run creation")
	check_contains(model.banner, "EAWR-MODS-0003", "diagnostics survive list/load/revalidation")
	_finish(model)


func test_play_waits_for_resolve_and_service_save() -> void:
	var profile: Dictionary = _profile()
	profile["launch"] = {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": profile}, 5)
	var model: ManagerModel = _open(plan, true)
	var seen: Array[Dictionary] = []
	model.play_requested.connect(func(saved: Dictionary, _root: String) -> void: seen.append(saved))
	model.save_launch("front-end", "separate", 72, true)
	check(seen.is_empty(), "no handoff while resolver/save pending")
	_pump(model)
	check_equal(seen, [_profile()] as Array[Dictionary], "handoff uses service-accepted profile")
	_finish(model)


func test_non_launchable_creation_missing_parent_and_cycle() -> void:
	for response_id: int in [11, 12]:
		var plan: Array[Dictionary] = []
		_add(plan, "chain.resolve", _resolve_params("mods:unknown"), response_id)
		var model: ManagerModel = _open(plan)
		model.create([{"name": "Blocked", "leaf": "mods:unknown"}])
		_pump(model)
		_assert_blocked(model, response_id)
		_finish(model)


func test_non_launchable_saved_chain_blocks_save_and_play() -> void:
	for response_id: int in [11, 12]:
		var plan: Array[Dictionary] = []
		_add(plan, "chain.resolve", _resolve_params(), response_id)
		var model: ManagerModel = _open(plan, true)
		var played: Array[Dictionary] = []
		model.play_requested.connect(func(profile: Dictionary, _root: String) -> void: played.append(profile))
		model.save_launch("front-end", "safe", 0, true)
		_pump(model)
		_assert_blocked(model, response_id)
		model.save_launch("front-end", "safe", 0, true)
		check(played.is_empty(), "non-launchable profile never emits Play")
		check_contains(model.banner, "EAWR-MODS-", "Play keeps resolver diagnostics")
		_finish(model)


func test_loaded_non_launchable_profile_cannot_play() -> void:
	var model: ManagerModel = _open([], true, false, 11)
	_assert_blocked(model, 11)
	_finish(model)


func test_service_failure_is_banner_and_releases_controls() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "profile.delete", {"id": "fixture"}, 10)
	var model: ManagerModel = _open(plan, true)
	model.delete_profile()
	_pump(model)
	check_contains(model.banner, "EAWR-MODS-SVC-0005", "recorded whole-request error")
	check(not model.busy, "error releases controls")
	_finish(model)


func test_delete_last_profile_restores_first_run_and_dialog_suggestions() -> void:
	for action: String in ["Rename", "New", "Copy"]:
		var plan: Array[Dictionary] = []
		_add(plan, "profile.delete", {"id": "fixture"}, 8)
		_add(plan, "profile.list", {}, 9)
		var model: ManagerModel = _open(plan, true)
		var screen: ManagerScreen = _screen(model)
		var button: Button = screen.get_node("%" + action) as Button
		button.pressed.emit()
		var dialog: ConfirmationDialog = screen.get_node("%ProfileDialog") as ConfirmationDialog
		dialog.hide()
		model.delete_profile()
		_pump(model)
		check(model.first_run, "last deletion returns to first run")
		var suggested: Tree = screen.get_node("%Suggested") as Tree
		check_equal(suggested.get_root().get_child_count(), 1, "unmodded suggestion survives cancelled dialog")
		screen.free()
		_finish(model)


func test_refresh_preserves_unsaved_launch_editor_and_uses_real_pages() -> void:
	var plan: Array[Dictionary] = []
	_discovery(plan)
	_list_load(plan)
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var fps: SpinBox = screen.get_node("%FPS") as SpinBox
	fps.value = 60
	model.show_error("Editing error")
	model.refresh()
	_pump(model)
	check_equal(model.records.size(), 2, "refresh replaces catalog through both pages")
	check_equal(fps.value, 60.0, "same-profile refresh preserves editor draft")
	screen.free()
	_finish(model)


func test_first_run_focus_and_main_focus_order() -> void:
	for existing: bool in [false, true]:
		var model: ManagerModel = _open([], existing)
		var screen: ManagerScreen = _screen(model)
		var names: Array[String] = ["Suggested", "Create", "Skip"]
		if existing:
			names = ["Profiles", "New", "Copy", "Rename", "Delete", "Layers", "Mode", "RenderThread", "FPS", "SaveLaunch", "Play", "Refresh"]
		for index: int in names.size() - 1:
			var control: Control = screen.get_node("%" + names[index]) as Control
			var next: Control = screen.get_node("%" + names[index + 1]) as Control
			if control is SpinBox:
				var spin: SpinBox = control
				control = spin.get_line_edit()
			if next is SpinBox:
				var next_spin: SpinBox = next
				next = next_spin.get_line_edit()
			check_equal(control.get_node(control.focus_next), next, "focus after " + names[index])
		screen.free()
		_finish(model)


func _assert_blocked(model: ManagerModel, response_id: int) -> void:
	check(not model.can_play(), "launchable false prevents Play")
	for diagnostic: Dictionary in ManagerModel.rows(_result(response_id).get("diagnostics")):
		check_contains(model.banner, str(diagnostic["code"]), "domain code retained")
		check_contains(model.banner, str(diagnostic["message"]), "service explanation retained")
	var screen: ManagerScreen = _screen(model)
	var banner: Label = screen.get_node("%Banner") as Label
	check(banner.visible, "diagnostic banner visible")
	var play: Button = screen.get_node("%Play") as Button
	check(play.disabled, "Play control disabled")
	screen.free()


func _open(after: Array[Dictionary], existing: bool = false, missing: bool = false, resolution: int = 4) -> ManagerModel:
	var plan: Array[Dictionary] = []
	_add(plan, "hello", {"client": "eawr-launcher", "client_version": "ignored", "protocol": {"major": 1, "min_minor": 1}}, 1)
	_add(plan, "game.find", {}, 13 if missing else 2)
	_discovery(plan)
	if existing:
		_list_load(plan, resolution)
	else:
		_add(plan, "profile.list", {}, 9)
	plan.append_array(after)
	_add(plan, "shutdown", {}, 14)
	var lines: PackedStringArray = PackedStringArray()
	for entry: Dictionary in plan:
		lines.append(JSON.stringify(entry))
	_transport = ReplayTransport.new(lines)
	var client: ModsServiceClient = ModsServiceClient.new()
	var model: ManagerModel = ManagerModel.new(client)
	model.profile_id_factory = func() -> String: return "fixture"
	check(client.start(_transport), "recorded responses open")
	client.poll()
	model.begin()
	_pump(model)
	check(model.loaded, "bootstrap finished")
	check_equal(client.state, ModsServiceClient.State.READY, "service ready")
	return model


func _discovery(plan: Array[Dictionary]) -> void:
	_add(plan, "mods.discover", {}, 3)
	_add(plan, "mods.discover", {"cursor": "<cursor>"}, 15)


func _list_load(plan: Array[Dictionary], resolution: int = 4) -> void:
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	_add(plan, "chain.resolve", _resolve_params(), resolution)


func _add(plan: Array[Dictionary], method: String, params: Dictionary, response_id: int) -> void:
	plan.append({"dir": "c2s", "msg": {"id": response_id, "method": method, "params": params}})
	plan.append({"dir": "s2c", "msg": _response(response_id)})


func _response(id: int) -> Dictionary:
	if _recorded.is_empty():
		var text: String = FileAccess.get_file_as_string("res://tests/transcripts/model_methods.jsonl")
		for line: String in text.split("\n"):
			if line.is_empty():
				continue
			var entry: Dictionary = ManagerModel.object(JSON.parse_string(line))
			if str(entry.get("dir")) == "meta":
				check_equal(ManagerModel.object(entry.get("msg")).get("recorded_by"), "eawr_mods_service", "real recording")
			elif str(entry.get("dir")) == "s2c":
				var message: Dictionary = ManagerModel.object(entry.get("msg"))
				_recorded[int(str(message["id"]))] = message
	var response: Dictionary = _recorded[id]
	return response.duplicate(true)


func _result(id: int) -> Dictionary:
	return ManagerModel.object(_response(id).get("result"))


func _profile() -> Dictionary:
	return ManagerModel.object(_result(7).get("profile"))


static func _resolve_params(leaf: String = "mods:Leaf") -> Dictionary:
	return {"leaf": leaf, "known_chains": JSON.parse_string(FileAccess.get_file_as_string("res://data/known-chains.json")), "edges": []}


static func _pump(model: ManagerModel) -> void:
	for index: int in 24:
		model.client.poll()


static func _screen(model: ManagerModel) -> ManagerScreen:
	var scene: PackedScene = load("res://scenes/manager.tscn")
	var screen: ManagerScreen = scene.instantiate() as ManagerScreen
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(screen)
	screen.bind(model)
	return screen


func _finish(model: ManagerModel) -> void:
	check(not model.busy, "flow finished")
	check_equal(model.client.pending_count(), 0, "no pending requests")
	model.client.shutdown()
	check(_transport.is_finished(), "all requests consumed, including shutdown")
	check(_transport.last_error().is_empty(), "no request mismatches: " + _transport.last_error())

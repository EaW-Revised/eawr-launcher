extends TestCase


func test_first_run_zero_one_three_playable_items() -> void:
	for count: int in [0, 1, 3]:
		var model: ManagerModel = _open("manager_first_%d.jsonl" % count)
		check(model.first_run, "first run with %d playable items" % count)
		check_equal(model.suggestions().size(), count + 1, "one per playable plus unmodded")
		check_equal(str(model.suggestions()[-1]["name"]), "Unmodded FoC", "unmodded is always offered")
		check_equal(model.records.size(), count + (1 if count > 0 else 0), "all pages and parent-only records retained")
		check(model.banner.is_empty(), "bootstrap has no replay mismatch")
		model.skip()
		check(not model.first_run, "skip opens empty main screen")
		model.client.shutdown()


func test_missing_game_is_visible_and_cannot_play() -> void:
	var model: ManagerModel = _open("manager_game_missing.jsonl")
	check(model.game.get("root") == null, "game not found")
	check(not model.can_play(), "no game cannot play")
	var screen: ManagerScreen = _screen(model)
	var game_label: Label = screen.get_node("%Game") as Label
	check_contains(game_label.text, "not found", "missing-game label")
	var create: Button = screen.get_node("%Create") as Button
	check(create.disabled, "cannot create launchable suggestions without game")
	screen.free()
	model.client.shutdown()


func test_create_delete_round_trip_through_service() -> void:
	var model: ManagerModel = _open("manager_round_trip.jsonl")
	model.create([model.suggestions()[0]])
	_pump(model)
	check_equal(model.profiles.size(), 1, "created profile is listed")
	check_equal(str(model.selected.get("name")), "Unmodded FoC", "saved profile loaded")
	check(model.can_play(), "loaded available profile can play")
	model.delete_profile()
	_pump(model)
	check_equal(model.profiles.size(), 0, "deleted profile is gone")
	check(model.selected.is_empty(), "selection cleared")
	check(model.banner.is_empty(), "exact replay proves save/list/load/delete params")
	model.client.shutdown()


func test_rename_and_copy_are_saved_by_service() -> void:
	var model: ManagerModel = _open("manager_edit.jsonl")
	model.rename_profile("Renamed synthetic")
	_pump(model)
	check_equal(str(model.selected.get("name")), "Renamed synthetic", "rename persisted")
	model.profile_id_factory = func() -> String: return "profile-copy"
	model.copy_profile("Copied synthetic")
	_pump(model)
	check_equal(model.profiles.size(), 2, "copy retains original")
	check_equal(str(model.selected.get("id")), "profile-copy", "copy has its own id")
	check(model.banner.is_empty(), "exact replay proves both saves and reloads")
	model.client.shutdown()


func test_refresh_runs_discovery_again() -> void:
	var model: ManagerModel = _open("manager_refresh.jsonl")
	check_equal(model.records.size(), 0, "empty before refresh")
	model.refresh()
	_pump(model)
	check_equal(model.records.size(), 4, "refresh gets new installed rows")
	check_equal(model.suggestions().size(), 4, "three playable, one parent-only, unmodded")
	check(model.banner.is_empty(), "refresh requests match transcript")
	model.client.shutdown()


func test_create_selected_serializes_saves_and_loads_all_profile_pages() -> void:
	var model: ManagerModel = _open("manager_multiple.jsonl")
	var next_id: Array[int] = [0]
	model.profile_id_factory = func() -> String:
		next_id[0] += 1
		return "profile-%d" % next_id[0]
	model.create([model.suggestions()[0], model.suggestions()[0]])
	_pump(model)
	check_equal(model.profiles.size(), 2, "both saves and both profile pages")
	check_equal(str(model.selected.get("id")), "profile-2", "last created profile selected")
	check(not model.can_play(), "service downloading status blocks play")
	check(model.banner.is_empty(), "every request matched")
	model.client.shutdown()


func test_chain_rows_and_fixed_base_rows() -> void:
	var model: ManagerModel = _open("manager_chain.jsonl")
	model.create([model.suggestions()[0]])
	_pump(model)
	check_equal(model.layer_rows.size(), 2, "resolved chain comes from service")
	check_equal(str(model.layer_rows[1].get("why")), "known-chain", "edge provenance preserved")
	var screen: ManagerScreen = _screen(model)
	var layers: Tree = screen.get_node("%Layers") as Tree
	var root: TreeItem = layers.get_root()
	check_equal(root.get_child_count(), 4, "mod rows and fixed FoC/EaW")
	check_equal(root.get_child(0).get_text(0), "Synthetic pack 1", "leaf first")
	check_equal(root.get_child(2).get_text(0), "Forces of Corruption", "FoC penultimate")
	check_equal(root.get_child(3).get_text(0), "Empire at War", "EaW last")
	check_equal(root.get_child(1).get_text(2), "installed", "status uses words")
	screen.free()
	model.client.shutdown()


func test_service_error_surfaces_as_banner() -> void:
	var model: ManagerModel = _open("manager_error.jsonl")
	model.create([model.suggestions()[0]])
	_pump(model)
	check_contains(model.banner, "EAWR-MODS-SVC-0011", "stable code")
	check(not model.busy, "error releases busy state")
	var screen: ManagerScreen = _screen(model)
	var banner: Label = screen.get_node("%Banner") as Label
	check(banner.visible, "error banner visible")
	check_contains(banner.text, "Synthetic save failed", "message visible")
	screen.free()
	model.client.shutdown()


func test_play_saves_settings_before_handoff() -> void:
	var model: ManagerModel = _open("manager_play.jsonl")
	var seen: Array[Dictionary] = []
	model.play_requested.connect(func(profile: Dictionary, _root: String) -> void: seen.append(profile))
	model.save_launch("front-end", "separate", 72, true)
	check_equal(seen.size(), 0, "no handoff before service accepts save")
	_pump(model)
	check_equal(seen.size(), 1, "one handoff after save")
	var launch: Dictionary = ManagerModel.object(seen[0].get("launch"))
	check_equal(str(launch.get("render_thread")), "separate", "saved override handed off")
	check(model.banner.is_empty(), "replay matched save")
	model.client.shutdown()


func test_direct_play_arguments_preserve_leaf_order_and_spaces() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-game-project": "synthetic game project"})
	var profile: Dictionary = {"layers": [{"root": "leaf folder"}, {"root": "parent folder"}],
		"launch": {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72}}
	check_equal(launcher.arguments_for(profile, "game folder"), PackedStringArray([
		"--path", "synthetic game project", "--render-thread", "separate", "--max-fps", "72", "--",
		"--eawr-front-end", "--eawr-game-root", "game folder", "--eawr-mod-root", "leaf folder;parent folder"]),
		"argument vector, without starting a process")
	check(not launcher.should_quit, "direct mode keeps manager open")
	check(not launcher.play({}, "game folder"), "missing runtime reports an error")
	check(not launcher.error_message.is_empty(), "launch error explains missing arguments")


func test_loop_play_writes_atomic_action_and_requests_exit_zero() -> void:
	var path: String = "user://test-next-action.json"
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop": path})
	check(launcher.play({"id": "synthetic-profile"}, ""), "action written")
	check(launcher.should_quit, "manager must quit after successful handoff")
	var action: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(path)))
	check_equal(action, {"action": "launch-profile", "profile": "synthetic-profile"}, "exact launcher payload")
	check(not FileAccess.file_exists(path + ".tmp"), "temporary file was renamed")
	check(launcher.play({"id": "second-profile"}, ""), "atomic replacement of existing action")
	action = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(path)))
	check_equal(str(action.get("profile")), "second-profile", "replacement committed")
	DirAccess.remove_absolute(path)
	var broken: GameLauncher = GameLauncher.new({"--eawr-launch-loop": "user://absent-dir/action.json"})
	check(not broken.play({"id": "test"}, ""), "failed handoff stays open")
	check(not broken.should_quit, "failed write cannot quit")


func test_focus_order_uses_visible_controls() -> void:
	var model: ManagerModel = _open("manager_first_1.jsonl")
	var screen: ManagerScreen = _screen(model)
	var suggested: Tree = screen.get_node("%Suggested") as Tree
	var create: Button = screen.get_node("%Create") as Button
	check_equal(suggested.get_node(suggested.focus_next), create, "first run traversal follows layout")
	check_equal(suggested.focus_neighbor_bottom, suggested.focus_next, "controller direction matches keyboard")
	screen.free()
	model.client.shutdown()


func _open(file: String) -> ManagerModel:
	var client: ModsServiceClient = ModsServiceClient.new()
	var model: ManagerModel = ManagerModel.new(client)
	model.profile_id_factory = func() -> String: return "profile-test"
	var transport: ReplayTransport = ReplayTransport.from_file("res://tests/transcripts/" + file)
	check(transport.is_draft, "fixture explicitly marked draft")
	check(client.start(transport), "transcript opens")
	client.poll()
	model.begin()
	_pump(model)
	check_equal(client.state, ModsServiceClient.State.READY, "service remains ready")
	check(model.loaded, "bootstrap finished")
	return model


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

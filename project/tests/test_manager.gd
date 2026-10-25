extends TestCase

var _transport: ReplayTransport = null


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
		_finish(model)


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
	_finish(model)


func test_create_delete_round_trip_through_service() -> void:
	var model: ManagerModel = _open("manager_round_trip.jsonl")
	model.create([model.suggestions()[0]])
	check(model.busy, "create is pending")
	_pump(model)
	check(not model.busy, "create finished")
	check_equal(model.profiles.size(), 1, "created profile is listed")
	check_equal(str(model.selected.get("name")), "Unmodded FoC", "saved profile loaded")
	check(model.can_play(), "loaded available profile can play")
	model.delete_profile()
	check(model.busy, "delete is pending")
	_pump(model)
	check(not model.busy, "delete finished")
	check_equal(model.profiles.size(), 0, "deleted profile is gone")
	check(model.selected.is_empty(), "selection cleared")
	check(model.banner.is_empty(), "exact replay proves save/list/load/delete params")
	_finish(model)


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
	_finish(model)


func test_refresh_runs_discovery_again() -> void:
	var model: ManagerModel = _open("manager_refresh.jsonl")
	check_equal(model.records.size(), 0, "empty before refresh")
	model.refresh()
	_pump(model)
	check_equal(model.records.size(), 4, "refresh gets new installed rows")
	check_equal(model.suggestions().size(), 4, "three playable, one parent-only, unmodded")
	check(model.banner.is_empty(), "refresh requests match transcript")
	_finish(model)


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
	_finish(model)


func test_chain_rows_and_fixed_base_rows() -> void:
	var model: ManagerModel = _open("manager_chain.jsonl")
	model.create([model.suggestions()[0]])
	_pump(model)
	check_equal(model.layer_rows.size(), 2, "resolved chain comes from service")
	check_equal(str(model.layer_rows[1].get("why")), "modinfo", "edge provenance preserved")
	var screen: ManagerScreen = _screen(model)
	var layers: Tree = screen.get_node("%Layers") as Tree
	var root: TreeItem = layers.get_root()
	check_equal(root.get_child_count(), 4, "mod rows and fixed FoC/EaW")
	check_equal(root.get_child(0).get_text(0), "Synthetic pack 1", "leaf first")
	check_equal(root.get_child(2).get_text(0), "Forces of Corruption", "FoC penultimate")
	check_equal(root.get_child(3).get_text(0), "Empire at War", "EaW last")
	check_equal(root.get_child(1).get_text(2), "installed", "status uses words")
	var warnings: Label = screen.get_node("%Warnings") as Label
	check_contains(warnings.text, "EAWR-MODS-0004", "record warning has visible stable code")
	screen.free()
	_finish(model)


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
	_finish(model)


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
	_finish(model)


func test_direct_argument_vector_preserves_leaf_order_and_spaces() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-game-project": "synthetic game project"})
	var profile: Dictionary = {"layers": [{"root": "leaf folder"}, {"root": "parent folder"}],
		"launch": {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72}}
	check_equal(launcher.arguments_for(profile, "game folder"), PackedStringArray([
		"--path", "synthetic game project", "--render-thread", "separate", "--max-fps", "72", "--",
		"--eawr-front-end", "--eawr-game-root", "game folder", "--eawr-mod-root", "leaf folder;parent folder"]),
		"argument vector, without starting a process")
	# Godot OS.create_process owns platform quoting; this test asserts the vector only.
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
	_finish(model)


func test_unsaved_launch_settings_survive_refresh_and_error_banner() -> void:
	var model: ManagerModel = _open("manager_settings_refresh.jsonl")
	var screen: ManagerScreen = _screen(model)
	var fps: SpinBox = screen.get_node("%FPS") as SpinBox
	var render_thread: OptionButton = screen.get_node("%RenderThread") as OptionButton
	fps.value = 60
	render_thread.select(1)
	model.show_error("Synthetic editing error")
	check_equal(fps.value, 60.0, "error banner preserves FPS draft")
	check_equal(render_thread.selected, 1, "error banner preserves render draft")
	model.refresh()
	check_equal(fps.value, 60.0, "refresh start preserves FPS draft")
	_pump(model)
	check_equal(fps.value, 60.0, "same-profile reload preserves FPS draft")
	check_equal(render_thread.selected, 1, "same-profile reload preserves render draft")
	screen.free()
	_finish(model)


func test_cancelled_profile_dialogs_do_not_empty_first_run_suggestions() -> void:
	for action: String in ["Rename", "New", "Copy"]:
		var model: ManagerModel = _open("manager_menu_delete.jsonl")
		var screen: ManagerScreen = _screen(model)
		var button: Button = screen.get_node("%" + action) as Button
		button.pressed.emit()
		var dialog: ConfirmationDialog = screen.get_node("%ProfileDialog") as ConfirmationDialog
		dialog.hide()
		model.delete_profile()
		_pump(model)
		check(model.first_run, "delete last returns to first run after " + action)
		var suggested: Tree = screen.get_node("%Suggested") as Tree
		var root: TreeItem = suggested.get_root()
		check(root != null, "first-run tree exists after " + action)
		if root != null:
			check_equal(root.get_child_count(), 1, "unmodded row exists after " + action)
		screen.free()
		_finish(model)


func test_game_status_is_unknown_or_checking_until_find_answers() -> void:
	var client: ModsServiceClient = ModsServiceClient.new()
	var model: ManagerModel = ManagerModel.new(client)
	var screen: ManagerScreen = _screen(model)
	var label: Label = screen.get_node("%Game") as Label
	check_contains(label.text, "unknown", "service missing cannot mean game missing")
	_transport = ReplayTransport.from_file("res://tests/transcripts/manager_first_0.jsonl")
	client.start(_transport)
	check_contains(label.text, "connecting", "connecting label")
	check(not label.text.contains("not found"), "no premature missing-game claim")
	client.poll()
	check_contains(label.text, "checking", "hello accepted but game not answered")
	model.begin()
	_pump(model)
	check_contains(label.text, "found (Steam)", "game result replaces checking state")
	screen.free()
	_finish(model)


func test_failed_batch_lists_saved_profiles_and_keeps_error_visible() -> void:
	var model: ManagerModel = _open("manager_batch_error.jsonl")
	var next_id: Array[int] = [0]
	model.profile_id_factory = func() -> String:
		next_id[0] += 1
		return "profile-%d" % next_id[0]
	model.create([model.suggestions()[0], model.suggestions()[0]])
	_pump(model)
	check_equal(model.profiles.size(), 1, "successful earlier save remains visible")
	check(not model.first_run, "failed batch no longer invites duplicate creation")
	check_equal(str(model.selected.get("id")), "profile-1", "saved profile loaded")
	check_contains(model.banner, "Synthetic second save failed", "failure remains visible after recovery")
	_finish(model)


func test_semicolon_in_root_refuses_direct_launch() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-godot": "never-started-runtime",
		"--eawr-game-project": "synthetic-project"})
	var profile: Dictionary = {"layers": [{"root": "synthetic;folder"}],
		"launch": {"render_thread": "safe", "frame_rate_limit": 60}}
	check(launcher.arguments_for(profile, "game").is_empty(), "ambiguous root has no argument vector")
	check(not launcher.play(profile, "game"), "refused before process creation")
	check_contains(launcher.error_message, "contains ';'", "clear root delimiter error")
	check(not launcher.should_quit, "manager stays open on rejected roots")


func test_main_focus_order() -> void:
	var model: ManagerModel = _open("manager_main.jsonl")
	var screen: ManagerScreen = _screen(model)
	var names: Array[String] = ["Profiles", "New", "Copy", "Rename", "Delete", "Layers",
		"Mode", "RenderThread", "FPS", "SaveLaunch", "Play", "Refresh"]
	for index: int in names.size() - 1:
		var control: Control = screen.get_node("%" + names[index]) as Control
		var next: Control = screen.get_node("%" + names[index + 1]) as Control
		if control is SpinBox:
			var spin: SpinBox = control
			control = spin.get_line_edit()
		if next is SpinBox:
			var next_spin: SpinBox = next
			next = next_spin.get_line_edit()
		check_equal(control.get_node(control.focus_next), next, "main traversal after " + names[index])
	screen.free()
	_finish(model)


func _open(file: String) -> ManagerModel:
	var client: ModsServiceClient = ModsServiceClient.new()
	var model: ManagerModel = ManagerModel.new(client)
	model.profile_id_factory = func() -> String: return "profile-test"
	_transport = ReplayTransport.from_file("res://tests/transcripts/" + file)
	check(_transport.is_draft, "fixture explicitly marked draft")
	check(client.start(_transport), "transcript opens")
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


func _finish(model: ManagerModel) -> void:
	check(not model.busy, "flow finished with controls enabled")
	check_equal(model.client.pending_count(), 0, "no pending requests")
	model.client.shutdown()
	check(_transport.is_finished(), "all transcript entries consumed, including shutdown")
	check(_transport.last_error().is_empty(), "no replay mismatches")

extends TestCase


func test_direct_argument_vector_preserves_leaf_order_and_spaces() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-game-project": "synthetic game project"})
	var profile: Dictionary = {"layers": [{"root": "leaf folder"}, {"root": "parent folder"}],
		"launch": {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72}}
	check_equal(launcher.arguments_for(profile, "game folder"), PackedStringArray([
		"--path", "synthetic game project", "--render-thread", "separate", "--",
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


func test_semicolon_in_root_refuses_direct_launch() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-godot": "never-started-runtime",
		"--eawr-game-project": "synthetic-project"})
	var profile: Dictionary = {"layers": [{"root": "synthetic;folder"}],
		"launch": {"render_thread": "safe", "frame_rate_limit": 60}}
	check(launcher.arguments_for(profile, "game").is_empty(), "ambiguous root has no argument vector")
	check(not launcher.play(profile, "game"), "refused before process creation")
	check_contains(launcher.error_message, "contains ';'", "clear root delimiter error")
	check(not launcher.should_quit, "manager stays open on rejected roots")

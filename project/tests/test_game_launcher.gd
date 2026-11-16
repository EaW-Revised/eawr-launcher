extends TestCase


class ScreenLauncher extends GameLauncher:
	var screen: int = 0
	var grants: int = 0
	var action_existed_at_grant: bool = false

	func _current_screen() -> int:
		return screen

	func _allow_game_foreground() -> void:
		grants += 1
		action_existed_at_grant = FileAccess.file_exists(str(options.get("--eawr-launch-loop", "")))


func test_launch_uses_the_screen_at_play_time_for_direct_and_loop_handoffs() -> void:
	var launcher: ScreenLauncher = ScreenLauncher.new({"--eawr-game-project": "synthetic project"})
	var profile: Dictionary = {"id": "screen-profile", "launch": {"render_thread": "safe", "frame_rate_limit": 60}}
	for screen: int in [0, 2]:
		launcher.screen = screen
		var args: PackedStringArray = launcher.arguments_for(profile, "game")
		var index: int = args.find("--eawr-launcher-screen")
		check(index > args.find("--"), "screen is a game startup argument")
		check_equal(args[index + 1], str(screen), "reads the current screen each time")
		var extra: PackedStringArray = launcher.instance_arguments("profile", "data", "game")
		check_equal(extra.slice(extra.find("--")), PackedStringArray(["--", "--eawr-launcher-screen", str(screen)]),
			"additional instance carries the same current screen")
	var path: String = "user://test-screen-action.json"
	launcher.options["--eawr-launch-loop"] = path
	for stay_open: String in ["", "user://screen-running.json"]:
		DirAccess.remove_absolute(path)
		launcher.options["--eawr-launch-loop-stay-open"] = stay_open
		launcher.screen = 1
		check(launcher.play(profile, "game"), "loop handoff succeeds")
		check(not launcher.action_existed_at_grant, "foreground permission precedes publishing the request")
		var action: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(path)))
		check_equal(action.get("screen"), 1.0, "both loop modes carry the launcher's screen")
		check_equal(launcher.should_quit, stay_open.is_empty(), "existing exit behaviour retained")
		launcher.pending_profile = ""
	check_equal(launcher.grants, 2, "each Play grants once, polling never grants")
	DirAccess.remove_absolute(path)
	launcher.screen = -1
	check(not launcher.arguments_for(profile, "game").has("--eawr-launcher-screen"), "no screen hint when unavailable")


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


func test_direct_argument_vector_passes_fog_of_war_off_only_when_on() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-game-project": "synthetic game project"})
	var launch: Dictionary = {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72}
	var profile: Dictionary = {"layers": [{"root": "leaf folder"}], "launch": launch}
	check(not launcher.arguments_for(profile, "game folder").has("--eawr-no-fog"), "off by default")
	launch["no_fog"] = false
	check(not launcher.arguments_for(profile, "game folder").has("--eawr-no-fog"), "an explicit false stays off")
	launch["no_fog"] = "true"
	check(not launcher.arguments_for(profile, "game folder").has("--eawr-no-fog"), "only boolean true turns it on")
	launch["no_fog"] = true
	check_equal(launcher.arguments_for(profile, "game folder"), PackedStringArray([
		"--path", "synthetic game project", "--render-thread", "separate", "--",
		"--eawr-front-end", "--eawr-game-root", "game folder", "--eawr-no-fog", "--eawr-mod-root", "leaf folder"]),
		"one game flag, after the game root")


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


func test_stay_open_pending_running_and_result() -> void:
	var path: String = "user://test-stay-action.json"
	var state_path: String = "user://game-running.json"
	var result_path: String = "user://launch-result.json"
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(state_path)
	var old: FileAccess = FileAccess.open(result_path, FileAccess.WRITE)
	old.store_string("old")
	old.close()
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop": path, "--eawr-launch-loop-stay-open": state_path})
	check(launcher.play({"id": "profile-a"}, ""), "stay-open request succeeds")
	check(not launcher.should_quit, "manager stays open")
	check(not FileAccess.file_exists(result_path), "old result removed")
	var action: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(path)))
	check_equal(action.get("stay_open"), true, "stay-open flag submitted")
	launcher.poll()
	check_equal(launcher.locked_profile(), "profile-a", "pending remains locked without state")
	check(not launcher.play({"id": "profile-b"}, ""), "second launch blocked")
	var state: FileAccess = FileAccess.open(state_path, FileAccess.WRITE)
	state.store_string(JSON.stringify({"profile": "profile-a", "pid": 123}))
	state.close()
	launcher.poll()
	check_equal(launcher.running_profile, "profile-a", "live running state observed")
	var other: FileAccess = FileAccess.open(result_path, FileAccess.WRITE)
	other.store_string(JSON.stringify({"profile": "other", "status": "finished", "exit_code": 0}))
	other.close()
	launcher.poll()
	check_equal(launcher.locked_profile(), "profile-a", "different profile result cannot release lock")
	DirAccess.remove_absolute(state_path)
	var result: FileAccess = FileAccess.open(result_path, FileAccess.WRITE)
	result.store_string(JSON.stringify({"profile": "profile-a", "status": "failed", "exit_code": 7}))
	result.close()
	launcher.poll()
	check_equal(launcher.locked_profile(), "", "result releases pending lock")
	check_contains(launcher.error_message, "7", "failure shown")
	DirAccess.remove_absolute(result_path)
	DirAccess.remove_absolute(path)


func test_clear_stale_running_state() -> void:
	var state_path: String = "user://game-running.json"
	var state: FileAccess = FileAccess.open(state_path, FileAccess.WRITE)
	state.store_string(JSON.stringify({"profile": "stale", "pid": 123}))
	state.close()
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop-stay-open": state_path})
	launcher.poll()
	check_equal(launcher.locked_profile(), "stale", "running state locks until cleared")
	check(launcher.clear_stale_state(), "stale state can be cleared")
	check(not FileAccess.file_exists(state_path), "state file removed")
	check_equal(launcher.locked_profile(), "", "clear releases lock")
	check(not launcher.clear_stale_state(), "missing state cannot be cleared")

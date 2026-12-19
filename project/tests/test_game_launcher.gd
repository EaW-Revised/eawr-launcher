extends TestCase


class GrantLauncher extends GameLauncher:
	var grants: int = 0
	var action_existed_at_grant: bool = false

	func _allow_game_foreground() -> void:
		grants += 1
		action_existed_at_grant = FileAccess.file_exists(str(options.get("--eawr-launch-loop", "")))


class FixedTickLauncher extends GameLauncher:
	var fake_pid: int = 1
	var attempts: int = 0

	func _name_token() -> String:
		var token: String = "%d-42-%d" % [fake_pid, attempts]
		attempts += 1
		return token


class FailedInstanceLauncher extends GameLauncher:
	func _start_instance(_executable: String, _args: PackedStringArray) -> int:
		return -1


func test_launch_never_tells_the_game_where_to_open() -> void:
	# #8382: the game keeps its own window place; no monitor hint goes to it, direct, extra instance or loop handoff.
	var launcher: GrantLauncher = GrantLauncher.new({"--eawr-game-project": "synthetic project"})
	var profile: Dictionary = {"id": "screen-profile", "launch": {"render_thread": "safe", "frame_rate_limit": 60}}
	var args: PackedStringArray = launcher.arguments_for(profile, "game")
	check(not args.has("--eawr-launcher-screen"), "no screen hint in the direct arguments")
	var extra: PackedStringArray = launcher.instance_arguments("profile", "data", "game")
	check_equal(extra.slice(extra.find("--")), PackedStringArray(["--"]), "additional instance carries nothing after the separator")
	var path: String = "user://test-screen-action.json"
	launcher.options["--eawr-launch-loop"] = path
	for stay_open: String in ["", "user://screen-running.json"]:
		DirAccess.remove_absolute(path)
		launcher.options["--eawr-launch-loop-stay-open"] = stay_open
		check(launcher.play(profile, "game"), "loop handoff succeeds")
		check(not launcher.action_existed_at_grant, "foreground permission precedes publishing the request")
		var action: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(path)))
		check(not action.has("screen"), "the loop request carries no screen")
		check_equal(launcher.should_quit, stay_open.is_empty(), "existing exit behaviour retained")
		launcher.pending_profile = ""
	check_equal(launcher.grants, 2, "each Play grants once, polling never grants")
	DirAccess.remove_absolute(path)


func test_direct_argument_vector_preserves_leaf_order_and_spaces() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-game-project": "synthetic game project"})
	var profile: Dictionary = {"layers": [{"root": "leaf folder"}, {"root": "parent folder"}],
		"launch": {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72}}
	check_equal(launcher.arguments_for(profile, "game folder"), PackedStringArray([
		"--path", "synthetic game project", "--",
		"--eawr-front-end", "--eawr-game-root", "game folder", "--eawr-mod-root", "leaf folder;parent folder"]),
		"argument vector, without starting a process")
	profile["launch"] = {"frame_rate_limit": 72}
	check(not launcher.arguments_for(profile, "game folder").has("--render-thread"),
		"no render thread flag: the game's own thread model (Separate) applies")
	check(launcher.error_message.is_empty(), "a profile without the retired keys is complete")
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
		"--path", "synthetic game project", "--",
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


func test_loop_hands_resolved_names_to_game() -> void:
	var path: String = "user://test-names-action.json"
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop": path})
	launcher.model = ManagerModel.new(ModsServiceClient.new())
	launcher.model.records = [{"key": "workshop:123", "name": "Étoile 雪"}, {"key": "workshop:456", "name": "Other"}]
	var profile: Dictionary = {"id": "synthetic-profile", "layers": [{"key": "workshop:123"}]}
	check(launcher.play(profile, ""), "action written")
	var action: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(path)))
	var names_path: String = str(action.get("mod_names_file", ""))
	check(names_path.is_absolute_path(), "names path is absolute")
	var document: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(names_path)))
	check_equal(document, {"version": 1.0, "names": {"workshop:123": "Étoile 雪"}}, "only the launched Unicode name is handed off")
	DirAccess.remove_absolute(names_path)
	DirAccess.remove_absolute(path)


func test_names_limit_counts_utf8_bytes() -> void:
	var launcher: GameLauncher = GameLauncher.new()
	launcher.model = ManagerModel.new(ModsServiceClient.new())
	var key: String = "workshop:123"
	var profile: Dictionary = {"layers": [{"key": key}, {"key": "workshop:456", "enabled": false}]}
	var base: int = JSON.stringify({"version": 1, "names": {key: ""}}).to_utf8_buffer().size()
	var record: Dictionary = {"key": key, "name": "é".repeat((GameLauncher.MAX_NAMES_BYTES - base) / 2)}
	launcher.model.records = [record, {"key": "workshop:456", "name": "Disabled"}]
	var path: String = launcher._write_names("user://", profile)
	check(not path.is_empty(), "a document at or immediately below the byte limit is accepted")
	check(FileAccess.get_file_as_bytes(path).size() <= GameLauncher.MAX_NAMES_BYTES, "UTF-8 bytes fit the reader")
	DirAccess.remove_absolute(path)
	record["name"] = str(record["name"]) + "éé"
	check(launcher._write_names("user://", profile).is_empty(), "oversized UTF-8 document is omitted")


func test_names_unique_at_same_tick_and_retry_collision() -> void:
	var folder: String = "user://names-collision-test"
	DirAccess.make_dir_recursive_absolute(folder)
	var first: FixedTickLauncher = FixedTickLauncher.new()
	var second: FixedTickLauncher = FixedTickLauncher.new()
	first.fake_pid = 7
	second.fake_pid = 8
	first.model = ManagerModel.new(ModsServiceClient.new())
	second.model = ManagerModel.new(ModsServiceClient.new())
	first.model.records = [{"key": "workshop:1", "name": "First"}]
	second.model.records = [{"key": "workshop:1", "name": "Second"}]
	var profile: Dictionary = {"layers": [{"key": "workshop:1"}]}
	var one: String = first._write_names(folder, profile)
	var two: String = second._write_names(folder, profile)
	check(not one.is_empty() and not two.is_empty() and one != two, "same tick in different processes gets distinct files")
	check_contains(FileAccess.get_file_as_string(one), "First", "the first published file is intact")
	check_contains(FileAccess.get_file_as_string(two), "Second", "the second file is complete")
	first.attempts = 0
	var three: String = first._write_names(folder, profile)
	check(not three.is_empty() and three != one, "an existing name causes a collision retry")
	check_contains(FileAccess.get_file_as_string(one), "First", "collision never overwrites the original")
	for path: String in [one, two, three]:
		DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)


func test_names_cleanup_failed_handoffs_and_old_files() -> void:
	var folder: String = "user://names-cleanup-test"
	DirAccess.make_dir_recursive_absolute(folder)
	var action: String = folder.path_join("action.json")
	DirAccess.make_dir_absolute(action) # A directory at the destination forces rename failure.
	var launcher: FailedInstanceLauncher = FailedInstanceLauncher.new({"--eawr-launch-loop": action, "--eawr-mods-service": folder.path_join("missing-service")})
	launcher.model = ManagerModel.new(ModsServiceClient.new())
	launcher.model.records = [{"key": "workshop:1", "name": "One"}]
	var profile: Dictionary = {"id": "one", "layers": [{"key": "workshop:1"}]}
	check(not launcher.play(profile, ""), "failed action rename is reported")
	check_equal(DirAccess.get_files_at(folder).size(), 0, "failed rename removes its names and temporary files")
	check(launcher.play_instance(profile, folder, "") <= 0, "failed additional process is reported")
	check_equal(DirAccess.get_files_at(folder).size(), 0, "failed process creation removes its names file")
	var old: String = launcher._write_names(folder, profile)
	var modified: int = int(FileAccess.get_modified_time(old))
	launcher._prune_names(folder, modified + GameLauncher.NAMES_MAX_AGE + 1)
	check(not FileAccess.file_exists(old), "expired names file is pruned")
	DirAccess.remove_absolute(action)
	DirAccess.remove_absolute(folder)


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


func test_failure_exit_code_is_a_whole_number() -> void:
	var path: String = "user://test-exit-code-action.json"
	var state_path: String = "user://game-running.json"
	var result_path: String = "user://launch-result.json"
	DirAccess.remove_absolute(state_path)
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop": path, "--eawr-launch-loop-stay-open": state_path})
	check(launcher.play({"id": "profile-a"}, ""), "stay-open request succeeds")
	var result: FileAccess = FileAccess.open(result_path, FileAccess.WRITE)
	result.store_string('{"profile": "profile-a", "status": "failed", "exit_code": 7.0}')
	result.close()
	launcher.poll()
	check_contains(launcher.error_message, "exit code 7)", "exit code has no decimals")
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


func test_skip_intros_argument_is_opt_in() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-game-project": "game"})
	var profile: Dictionary = {"launch": {"frame_rate_limit": 60}}
	check(not launcher.arguments_for(profile, "game").has("--eawr-skip-intros"), "off by default")
	profile["launch"]["skip_intros"] = true
	check(launcher.arguments_for(profile, "game").has("--eawr-skip-intros"), "on sends the flag")


func test_render_driver_is_an_engine_argument_before_the_separator() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-game-project": "game"})
	var profile: Dictionary = {"launch": {"frame_rate_limit": 60}}
	check(not launcher.arguments_for(profile, "game").has("--rendering-driver"), "default sends no engine argument")
	profile["launch"]["render_driver"] = "vulkan"
	check(not launcher.arguments_for(profile, "game").has("--rendering-driver"), "an unknown value is ignored")
	profile["launch"]["render_driver"] = "d3d12"
	var arguments: PackedStringArray = launcher.arguments_for(profile, "game")
	if OS.get_name() != "Windows":
		check(not arguments.has("--rendering-driver"), "never off Windows")
		return
	var flag: int = arguments.find("--rendering-driver")
	check(flag >= 0 and arguments[flag + 1] == "d3d12", "Direct3D 12 names the engine driver")
	check(flag < arguments.find("--"), "the engine argument is before the separator")
	check(arguments.find("--path") < flag, "the project path stays first")
	check(arguments.find("--eawr-front-end") > arguments.find("--"), "the game's own arguments stay after the separator")


func test_linux_direct_game_is_closed_with_manager() -> void:
	if not HostPlatform.posix():
		return
	var script: String = ProjectSettings.globalize_path("user://test-game-process.sh")
	var file: FileAccess = FileAccess.open(script, FileAccess.WRITE)
	file.store_string("#!/bin/sh\nsleep 30 &\necho $! > \"$0.child\"\nwait\n")
	file.close()
	FileAccess.set_unix_permissions(script, 448)
	var launcher: GameLauncher = GameLauncher.new({"--eawr-godot": script, "--eawr-game-project": "unused"})
	check(launcher.play({"id": "test", "launch": {"frame_rate_limit": 60}}, "/game"), "direct game started")
	var pid: int = launcher.direct_pid
	check(pid > 0, "direct game PID retained")
	var child_file: String = script + ".child"
	for attempt: int in 20:
		if FileAccess.file_exists(child_file):
			break
		OS.delay_msec(50)
	var child: int = int(FileAccess.get_file_as_string(child_file).strip_edges())
	check(child > 0, "game spawned a descendant")
	launcher.close_direct_game()
	for attempt: int in 20:
		if not OS.is_process_running(pid):
			break
		OS.delay_msec(50)
	check(not OS.is_process_running(pid), "the owned game exits on close")
	for attempt: int in 40:
		if child <= 0 or not OS.is_process_running(child):
			break
		OS.delay_msec(50)
	check(child > 0 and not OS.is_process_running(child), "the game's descendant exits on close")
	check_equal(launcher.direct_pid, 0, "closing forgets the owned group")
	DirAccess.remove_absolute(child_file)
	DirAccess.remove_absolute(script)


func test_direct_close_is_available_only_for_an_owned_group_not_already_closing() -> void:
	check(not GameLauncher.can_request_direct_close(0, false), "no owned group")
	check(GameLauncher.can_request_direct_close(123, false), "owned group can be closed")
	check(not GameLauncher.can_request_direct_close(123, true), "duplicate close is disabled")


func test_linux_force_close_terminates_owned_group() -> void:
	if not HostPlatform.posix():
		return
	var script: String = ProjectSettings.globalize_path("user://test-force-game.sh")
	var file: FileAccess = FileAccess.open(script, FileAccess.WRITE)
	file.store_string("#!/bin/sh\ntrap '' TERM\nsleep 30 &\necho $! > \"$0.child\"\necho ready > \"$0.ready\"\nwait\n")
	file.close()
	FileAccess.set_unix_permissions(script, 448)
	var launcher: GameLauncher = GameLauncher.new({"--eawr-godot": script, "--eawr-game-project": "unused"})
	check(launcher.play({"id": "test", "launch": {"frame_rate_limit": 60}}, "/game"), "direct game started")
	var pid: int = launcher.direct_pid
	for attempt: int in 40:
		if FileAccess.file_exists(script + ".ready"):
			break
		OS.delay_msec(50)
	check(FileAccess.file_exists(script + ".ready"), "game is ready")
	var child: int = int(FileAccess.get_file_as_string(script + ".child").strip_edges())
	check(launcher.request_direct_game_close(), "TERM sent to the owned group")
	for attempt: int in 120:
		if not OS.is_process_running(pid):
			break
		OS.delay_msec(50)
	check(not OS.is_process_running(pid), "TERM-resistant game group is killed after grace")
	for attempt: int in 40:
		if child > 0 and not GameLauncher.identity_alive(str(GameLauncher._read_process_stat(child).get("start_time", "")), GameLauncher._read_process_stat(child)):
			break
		OS.delay_msec(50)
	check(child > 0 and not GameLauncher.identity_alive(str(GameLauncher._read_process_stat(child).get("start_time", "")), GameLauncher._read_process_stat(child)), "descendant is gone or a zombie")
	launcher.close_direct_game()
	DirAccess.remove_absolute(script + ".ready")
	DirAccess.remove_absolute(script + ".child")
	DirAccess.remove_absolute(script)


func test_process_identity_rejects_reuse_exit_and_wrong_group() -> void:
	var stat: Dictionary = GameLauncher.parse_process_stat("123 (name with ) spaces) S 1 123 123 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 987 0")
	check(GameLauncher.identity_matches(123, "987", stat), "original live group leader")
	check(not GameLauncher.identity_matches(123, "986", stat), "reused pid rejected")
	check(not GameLauncher.identity_matches(123, "987", {}), "exited process rejected")
	stat["state"] = "Z"
	check(not GameLauncher.identity_matches(123, "987", stat), "zombie rejected")
	stat["state"] = "S"
	stat["pgid"] = "124"
	check(not GameLauncher.identity_matches(123, "987", stat), "wrong process group rejected")


func test_native_supervisor_names() -> void:
	check_equal(GameLauncher.native_launcher_name("Windows"), "EAWR.exe", "Windows supervisor")
	check_equal(GameLauncher.native_launcher_name("Linux"), "eawr", "Linux supervisor")
	check_equal("EAWR.app/Contents/Resources".path_join(GameLauncher.native_launcher_name("macOS")).simplify_path(),
		"EAWR.app/Contents/MacOS/EAWR", "macOS supervisor")
	check_equal(GameLauncher.parse_ps("Ss     512 Sat Dec 12 09:15:27 2026\n"),
		{"state": "S", "pgid": "512", "start_time": "Sat Dec 12 09:15:27 2026"}, "macOS process line")
	check(GameLauncher.parse_ps("\n").is_empty(), "no such process")

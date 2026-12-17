extends TestCase

func test_instance_scan_notifies_only_on_change() -> void:
	var main_script: GDScript = load("res://src/main.gd")
	var main: Control = main_script.new()
	var root: String = "user://instance-scan-notify-test"
	DirAccess.make_dir_recursive_absolute(root.path_join("launcher"))
	var instances: InstanceState = InstanceState.new(root)
	var launcher: GameLauncher = GameLauncher.new({})
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	main.set("_instances", instances)
	main.set("_launcher", launcher)
	main.set("_model", model)
	var notifications: Array[int] = [0]
	model.changed.connect(func() -> void: notifications[0] += 1)
	for unused: int in 5:
		main.call("_scan_instances")
	check_equal(notifications[0], 0, "unchanged scans do not notify")
	var path: String = root.path_join("launcher/game-running.json")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"profile": "alpha", "pid": 123}))
	file.close()
	main.call("_scan_instances")
	check_equal(notifications[0], 1, "new instance notifies")
	main.call("_scan_instances")
	check_equal(notifications[0], 1, "unchanged instance does not notify again")
	launcher.pending_profile = "alpha"
	main.call("_scan_instances")
	check_equal(notifications[0], 2, "primary pending change notifies")
	DirAccess.remove_absolute(path)
	main.call("_scan_instances")
	check_equal(instances.rows.size(), 0, "stopped instance removed")
	check_equal(notifications[0], 3, "stopped instance notifies")
	instances.pending[-1] = {"profile": "alpha"}
	main.call("_scan_instances")
	check(instances.pending.is_empty(), "exited pending process removed")
	check_equal(notifications[0], 4, "pending removal notifies")
	DirAccess.remove_absolute(root.path_join("launcher"))
	DirAccess.remove_absolute(root)
	main.free()

func test_running_panel_ticks_without_model_notification() -> void:
	var main_script: GDScript = load("res://src/main.gd")
	var main: Control = main_script.new()
	var instances: InstanceState = InstanceState.new("user://panel-tick-test")
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	model.instances = instances
	main.set("_instances", instances)
	main.set("_launcher", GameLauncher.new({}))
	main.set("_model", model)
	var panel: RunningPanel = RunningPanel.new()
	panel.bind(model)
	panel.summary.text = "sentinel"
	main.call("_scan_instances")
	check_equal(panel.summary.text, "sentinel", "unchanged scan does not render panel")
	panel._process(1.0)
	check_equal(panel.summary.text, "sentinel", "empty panel does not refresh on tick")
	instances.rows = [{"id": 1, "profile": "alpha", "pid": 123, "started": Time.get_unix_time_from_system() - 10.0, "verified": true}]
	var notifications: Array[int] = [0]
	model.changed.connect(func() -> void: notifications[0] += 1)
	panel._process(1.0)
	check_contains(panel.summary.text, "PID 123", "tick refreshes running uptime")
	var earlier: String = panel.summary.text
	instances.rows[0]["started"] = Time.get_unix_time_from_system() - 20.0
	panel._process(1.0)
	check(panel.summary.text != earlier, "next tick updates elapsed time")
	check_equal(notifications[0], 0, "tick does not notify model subscribers")
	panel.free()
	main.free()

func test_state_requires_later_lock_request_before_stale() -> void:
	var root: String = "user://instance-state-test"
	var directory: String = root.path_join("instances/2/launcher")
	DirAccess.make_dir_recursive_absolute(directory)
	var path: String = directory.path_join("game-running.json")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"profile": "alpha", "pid": 123}))
	file.close()
	var state: InstanceState = InstanceState.new(root)
	state.locks_requested()
	state.scan({}, [])
	state.locks_received()
	state.scan({}, [])
	check_equal(state.rows.size(), 1, "earlier request cannot prove the file stale")
	state.locks_requested()
	state.locks_received()
	state.scan({}, [2])
	check_equal(state.rows.size(), 1, "unreadable is not stale")
	state.scan({"alpha": [2]}, [])
	check_equal(state.rows.size(), 1, "live lock retained")
	check_equal(state.rows[0].get("verified"), true, "live row verified")
	state.scan({}, [])
	check_equal(state.rows.size(), 0, "later lock response proves stale")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
	DirAccess.remove_absolute(directory.get_base_dir())
	DirAccess.remove_absolute(directory.get_base_dir().get_base_dir())
	DirAccess.remove_absolute(root)

func test_pending_counts_toward_cap() -> void:
	var root: String = "user://instance-slots-test"
	var directory: String = root.path_join("instances/2")
	DirAccess.make_dir_recursive_absolute(directory)
	var claim: FileAccess = FileAccess.open(directory.path_join(".claim"), FileAccess.WRITE)
	claim.store_string("test")
	claim.close()
	var state: InstanceState = InstanceState.new(root)
	state.pending[3] = {"profile": "alpha"}
	check(state.profile_pending("alpha"), "pending profile locked")
	check_equal(state.count(), 1, "pending counts towards limit")
	DirAccess.remove_absolute(directory.path_join(".claim"))
	DirAccess.remove_absolute(directory)
	DirAccess.remove_absolute(directory.get_base_dir())
	DirAccess.remove_absolute(root)

func test_presence_and_cleanup() -> void:
	var root: String = "user://instance-presence-test"
	var first: ManagerPresence = ManagerPresence.new(root)
	var second: ManagerPresence = ManagerPresence.new(root)
	check(first.beat(), "first heartbeat")
	check(second.beat(), "second heartbeat")
	check(first.other_live(), "second window detected")
	check(not first.other_live(int(Time.get_unix_time_from_system()) + 3601), "expired heartbeat is not live")
	check(not FileAccess.file_exists(second.path), "expired heartbeat pruned")
	second.release()
	check(not first.other_live(), "closed window no longer present")
	var folder: String = root.path_join("instances/2")
	DirAccess.make_dir_recursive_absolute(folder.path_join("appdata"))
	var claim: FileAccess = FileAccess.open(folder.path_join(".claim"), FileAccess.WRITE)
	claim.store_string("claimed")
	claim.close()
	check_equal(InstanceCleanup.clean(root), 0, "claimed folder kept")
	DirAccess.remove_absolute(folder.path_join(".claim"))
	DirAccess.make_dir_recursive_absolute(folder.path_join("launcher"))
	var state_path: String = folder.path_join("launcher/game-running.json")
	var state: FileAccess = FileAccess.open(state_path, FileAccess.WRITE)
	state.store_string("{}")
	state.close()
	check_equal(InstanceCleanup.clean(root), 0, "folder with state kept")
	DirAccess.remove_absolute(state_path)
	var log: FileAccess = FileAccess.open(folder.path_join("launcher/launcher.log"), FileAccess.WRITE)
	log.store_string("old log")
	log.close()
	check_equal(InstanceCleanup.clean(root), 1, "stopped folder with only a log removed")
	first.release()
	DirAccess.remove_absolute(root.path_join("managers"))
	DirAccess.remove_absolute(root.path_join("instances"))
	DirAccess.remove_absolute(root)

func test_unreadable_primary_requires_clear_before_primary_play() -> void:
	var root: String = "user://instance-primary-test"
	var directory: String = root.path_join("launcher")
	DirAccess.make_dir_recursive_absolute(directory)
	var path: String = directory.path_join("game-running.json")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.close()
	var state: InstanceState = InstanceState.new(root)
	state.scan({}, [1])
	check(state.primary_uncertain(), "unreadable primary requires a decision")
	check_equal(state.count(), 0, "unreadable primary does not imply another game")
	var client: ModsServiceClient = ModsServiceClient.new(1)
	client.state = ModsServiceClient.State.READY
	var model: ManagerModel = ManagerModel.new(client)
	model.instances = state
	model.loaded = true
	model.game = {"root": "synthetic"}
	model.selected = {"id": "fixture"}
	model.selected_status = "ok"
	model.selected_launchable = true
	model.unreadable_instances = [1]
	check(not model.can_request_play(), "Play stays blocked while state is ambiguous")
	var next_action: String = directory.path_join("next-action.json")
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop": next_action, "--eawr-launch-loop-stay-open": path})
	launcher.poll()
	check(launcher.owns_state(path), "manager may clear its own primary state")
	check(not launcher.owns_state(root.path_join("instances/2/launcher/game-running.json")), "manager cannot clear another instance state")
	check(launcher.clear_stale_state(), "user can clear the ambiguous state")
	state.scan({}, [])
	model.unreadable_instances.clear()
	check(model.can_request_play(), "Play enabled after clear")
	check(launcher.play({"id": "fixture"}, "synthetic"), "primary handoff succeeds")
	check(FileAccess.file_exists(next_action), "primary action written")
	DirAccess.remove_absolute(next_action)
	DirAccess.remove_absolute(directory)
	DirAccess.remove_absolute(root)

func test_extra_instance_reads_its_own_game_window_place() -> void:
	# #8382: an extra instance's game runs with APPDATA = instances/<n>/appdata, so Play for it reads THAT window place,
	# found through the slot its native launcher claimed; without a file there the game opens on the primary.
	var root: String = "user://instance-window-place-test"
	var slot: String = root.path_join("instances/3")
	DirAccess.make_dir_recursive_absolute(slot)
	var claim: FileAccess = FileAccess.open(slot.path_join(".claim"), FileAccess.WRITE)
	claim.store_string(JSON.stringify({"pid": 4242, "process_start_time": "1"}))
	claim.close()
	var state: InstanceState = InstanceState.new(root)
	check_equal(state.claimed_id(4242), 3, "the slot whose claim names the PID")
	check_equal(state.claimed_id(5151), 0, "no claim yet")
	var folder: String = state.game_folder(3)
	var godot_dir: String = "godot" if OS.get_name() == "Linux" else "Godot"
	check_equal(folder, root.path_join("instances/3/appdata").path_join(godot_dir).path_join("app_userdata/EAWR Viewer"), "the instance's own game folder")
	var monitors: Array[Rect2i] = [Rect2i(0, 0, 1920, 1080), Rect2i(1920, 0, 2560, 1440)]
	check_equal(MainWindowGeometry.avoid_index(GameWindowPlace.monitor(folder), monitors, 0), 0,
		"no window place there yet: a first run, on the primary")
	DirAccess.make_dir_recursive_absolute(folder)
	var place: FileAccess = FileAccess.open(folder.path_join(GameWindowPlace.FILE), FileAccess.WRITE)
	place.store_string("eawr-window 1
screen=1920,0,2560,1440
position=2400,200
")
	place.close()
	check_equal(MainWindowGeometry.avoid_index(GameWindowPlace.monitor(folder), monitors, 0), 1,
		"its own last monitor, not instance 1's")
	DirAccess.remove_absolute(folder.path_join(GameWindowPlace.FILE))
	var parts: PackedStringArray = ["instances/3/appdata/" + godot_dir + "/app_userdata/EAWR Viewer", "instances/3/appdata/" + godot_dir + "/app_userdata",
		"instances/3/appdata/" + godot_dir, "instances/3/appdata"]
	for part: String in parts:
		DirAccess.remove_absolute(root.path_join(part))
	DirAccess.remove_absolute(slot.path_join(".claim"))
	DirAccess.remove_absolute(slot)
	DirAccess.remove_absolute(root.path_join("instances"))
	DirAccess.remove_absolute(root)


## The service's JSON numbers are floats: instance 1 arrives as 1.0, and Array.has(1) is false for [1.0]. The real window
## then dropped the running game's row after the first lock refresh and said "No games running" next to "in use by instance 1".
func test_service_lock_numbers_are_floats_and_still_verify_the_row() -> void:
	var root: String = "user://instance-float-locks-test"
	DirAccess.make_dir_recursive_absolute(root.path_join("launcher"))
	var path: String = root.path_join("launcher/game-running.json")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"profile": "alpha", "pid": 123}))
	file.close()
	var locks: Dictionary = ManagerState.object(JSON.parse_string('{"alpha": [1]}'))
	check_equal(typeof(locks["alpha"][0]), TYPE_FLOAT, "JSON gives floats, as the real service does")
	var none: Array[int] = []
	var instances: InstanceState = InstanceState.new(root)
	instances.scan(locks, none)
	instances.locks_requested()
	instances.locks_received()
	instances.scan(locks, none)
	check_equal(instances.rows.size(), 1, "the locked game keeps its row after a lock refresh")
	if instances.rows.size() == 1:
		check_equal(instances.rows[0].get("verified"), true, "and it is verified")
	check(not instances.primary_uncertain(), "instance 1 is not uncertain")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(root.path_join("launcher"))
	DirAccess.remove_absolute(root)



## Issue 20 (stay open during gameplay): main's once-a-second refresh follows one Play through pending, running, a normal
## exit, a crash, a manager restart while the game keeps running, and a stale state left by a killed EAWR.exe.
func test_stay_open_cycle_pending_running_exit_crash_restart_stale() -> void:
	var root: String = "user://issue20-stay-open-test"
	var state_path: String = root.path_join("launcher/game-running.json")
	var result_path: String = root.path_join("launcher/launch-result.json")
	var options: Dictionary = {"--eawr-launch-loop": root.path_join("launcher/next-action.json"),
		"--eawr-launch-loop-stay-open": state_path}
	DirAccess.make_dir_recursive_absolute(root.path_join("launcher"))
	var main: Control = (load("res://src/main.gd") as GDScript).new()
	var instances: InstanceState = InstanceState.new(root)
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	model.instances = instances
	model.selected = {"id": "alpha"}
	var launcher: GameLauncher = GameLauncher.new(options)
	main.set("_instances", instances)
	main.set("_launcher", launcher)
	main.set("_model", model)
	var current: Array[GameLauncher] = [launcher]
	var tick: Callable = func() -> void:
		current[0].poll()
		main.call("_scan_instances")
		main.call("_refresh_game_state")
	# Play: the request is pending until EAWR.exe publishes the running state.
	check(launcher.play({"id": "alpha"}, ""), "stay-open Play is accepted")
	check(not launcher.should_quit, "the manager stays open")
	tick.call()
	check_equal(model.game_profile, "alpha", "pending request shows the profile as starting")
	check(model.selected_locked(), "the launched profile is locked while pending")
	model.selected = {"id": "beta"}
	check(not model.selected_locked(), "another profile stays editable")
	model.selected = {"id": "alpha"}
	# Running: EAWR.exe publishes the state, the service verifies instance 1.
	model.service_locks = {"alpha": [1.0]}
	_write(state_path, {"profile": "alpha", "pid": OS.get_process_id()})
	tick.call()
	check_equal(model.game_profile, "alpha", "running game keeps the profile")
	check(model.selected_locked(), "the running profile stays locked")
	check_equal(model.state_warning, "", "a verified game has no stale warning")
	# Normal exit: the state goes, the result completes the request.
	model.service_locks = {}
	DirAccess.remove_absolute(state_path)
	_write(result_path, {"profile": "alpha", "status": "finished", "exit_code": 0.0})
	tick.call()
	check_equal(model.game_profile, "", "exit clears the running state")
	check(not model.selected_locked(), "the profile is editable again after exit")
	check_equal(model.banner, "", "a normal exit shows no error")
	# Crash: EAWR.exe reports the failed exit; the lock clears and the exit code is shown.
	check(launcher.play({"id": "alpha"}, ""), "Play again after exit")
	_write(state_path, {"profile": "alpha", "pid": OS.get_process_id()})
	tick.call()
	check_equal(model.game_profile, "alpha", "second run shows running")
	DirAccess.remove_absolute(state_path)
	_write(result_path, {"profile": "alpha", "status": "failed", "exit_code": 7.0})
	tick.call()
	check_equal(model.game_profile, "", "a crash clears the running state")
	check_contains(model.banner, "exit code 7)", "the crash exit code is shown")
	check(not model.selected_locked(), "the profile is editable again after a crash")
	# Manager restart (watchdog) while the game keeps running: no pending request, only the state file.
	launcher = GameLauncher.new(options)
	current[0] = launcher
	main.set("_launcher", launcher)
	model.service_locks = {"alpha": [1.0]}
	_write(state_path, {"profile": "alpha", "pid": OS.get_process_id()})
	tick.call()
	check_equal(model.game_profile, "alpha", "a restarted manager still shows the running game")
	check(model.selected_locked(), "and keeps its profile locked")
	model.service_locks = {}
	DirAccess.remove_absolute(state_path)
	tick.call()
	check_equal(model.game_profile, "", "and releases it when the game exits")
	# Stale: EAWR.exe was killed, the file stays and the service does not verify it.
	instances.locks_requested()
	instances.locks_received()
	_write(state_path, {"profile": "alpha", "pid": 1})
	tick.call()
	check_contains(model.state_warning, "cannot tell", "an unverified state warns")
	check(model.can_clear_game_state, "this manager may clear its own stale state")
	check(model.selected_locked(), "the stale profile stays locked until cleared")
	main.call("_clear_stale_state")
	check(not FileAccess.file_exists(state_path), "clearing removes the stale state")
	tick.call()
	check_equal(model.game_profile, "", "nothing runs after the clear")
	check_equal(model.state_warning, "", "the warning is gone")
	check(not model.selected_locked(), "the profile is editable again")
	DirAccess.remove_absolute(result_path)
	DirAccess.remove_absolute(root.path_join("launcher"))
	DirAccess.remove_absolute(root)
	main.free()


func _write(path: String, data: Dictionary) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func test_linux_limits_play_to_one_instance() -> void:
	check_equal(ManagerState.instance_limit("Linux", 4), 1, "direct Linux launch stays limited")
	check_equal(ManagerState.instance_limit("Linux", 4, true), 4, "Linux supervisor allows configured instances")
	check_equal(ManagerState.instance_limit("macOS", 4), 1, "macOS without the native launcher is limited too")
	check_equal(ManagerState.instance_limit("macOS", 4, true), 4, "and allows them with it")
	check_equal(ManagerState.instance_limit("Windows", 4), 4, "Windows keeps its configured limit")


func test_platform_instance_viewer_paths() -> void:
	check_equal(GameWindowPlace.folder_under_appdata("data", "Windows"), "data/Godot/app_userdata/EAWR Viewer", "Windows layout")
	check_equal(GameWindowPlace.folder_under_appdata("data", "Linux"), "data/godot/app_userdata/EAWR Viewer", "Linux XDG layout")
	check_equal(GameWindowPlace.folder_under_appdata("data", "macOS"), "data/Library/Application Support/Godot/app_userdata/EAWR Viewer", "macOS layout")


func test_linux_instance_folder_uses_xdg_layout() -> void:
	if OS.get_name() != "Linux":
		return
	check_equal(InstanceState.new("data").game_folder(2), "data/instances/2/appdata/godot/app_userdata/EAWR Viewer", "Linux redirected game data")

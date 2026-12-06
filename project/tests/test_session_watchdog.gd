extends TestCase


func test_heartbeat_is_authenticated_and_advances() -> void:
	var folder: String = "user://test-watchdog-heartbeat"
	DirAccess.make_dir_recursive_absolute(folder)
	var watchdog: SessionWatchdog = SessionWatchdog.new({"--eawr-watchdog": folder.path_join("watchdog.json"), "--eawr-watchdog-token": "current"})
	check(watchdog.heartbeat(), "heartbeat published")
	var first: Dictionary = UpdateJsonFile.read(folder.path_join("heartbeat.json"))
	check_equal(int(str(first.get("version", 0)).to_float()), 1, "heartbeat version")
	check_equal(str(first.get("token", "")), "current", "heartbeat token")
	check_equal(int(str(first.get("sequence", 0)).to_float()), 1, "initial heartbeat sequence")
	check(watchdog.heartbeat(), "next heartbeat published")
	check_equal(int(str(UpdateJsonFile.read(folder.path_join("heartbeat.json")).get("sequence", 0)).to_float()), 2, "heartbeat advances")
	DirAccess.remove_absolute(folder.path_join("heartbeat.json"))
	DirAccess.remove_absolute(folder)
	check(not SessionWatchdog.new().heartbeat(), "unconfigured session writes nothing")


func test_watchdog_ignores_stale_malformed_and_oversized_status() -> void:
	var path: String = "user://test-watchdog.json"
	var watchdog: SessionWatchdog = SessionWatchdog.new({"--eawr-watchdog": path, "--eawr-watchdog-token": "current"})
	check(watchdog.configured(), "native arguments enable the adapter")
	for document: Dictionary in [{"version": 1, "token": "old", "hung": true},
			{"version": 2, "token": "current", "hung": true}, {"version": 1, "token": "current", "hung": "true"}]:
		check(UpdateJsonFile.write(path, document), "synthetic status written")
		watchdog.poll()
		check(not watchdog.hung, "only this session and a boolean warning are accepted")
	check(UpdateJsonFile.write(path, {"version": 1, "token": "current", "hung": true}), "live status written")
	watchdog.poll()
	check(watchdog.hung, "native hung detection reaches the UI")
	check(UpdateJsonFile.write(path, {"version": 1, "token": "current", "hung": true, "hung_ms": 6000, "prompt": false}), "short stall written")
	watchdog.poll()
	check(not watchdog.hung, "a short stall that has not reached the native prompt is not a warning")
	check(UpdateJsonFile.write(path, {"version": 1, "token": "current", "hung": true, "hung_ms": 16000, "prompt": true}), "sustained hang written")
	watchdog.poll()
	check(watchdog.hung, "a sustained hang is a warning")
	check(UpdateJsonFile.write(path, {"version": 1, "token": "current", "hung": true, "prompt": "true"}), "malformed prompt written")
	watchdog.poll()
	check(not watchdog.hung, "a non-boolean prompt is ignored")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{".repeat(5000))
	file.close()
	watchdog.poll()
	check(not watchdog.hung, "oversized status ignored")
	DirAccess.remove_absolute(path)


func test_force_close_names_only_the_owned_native_session() -> void:
	var path: String = "user://test-watchdog.json"
	var watchdog: SessionWatchdog = SessionWatchdog.new({"--eawr-watchdog": path, "--eawr-watchdog-token": "current"})
	check(watchdog.force_close(), "force request written without waiting for any process")
	check(watchdog.closing, "UI shows the closing state")
	check_equal(UpdateJsonFile.read("user://force-close.json"), {"action": "force-close", "token": "current"}, "exact session request")
	DirAccess.remove_absolute("user://force-close.json")
	var standalone: SessionWatchdog = SessionWatchdog.new()
	check(not standalone.force_close(), "standalone launch cannot kill an unrelated native session")


func test_gpu_reset_result_is_clear_and_releases_profile() -> void:
	var state_path: String = "user://test-gpu-state/game-running.json"
	DirAccess.make_dir_recursive_absolute(state_path.get_base_dir())
	var result_path: String = state_path.get_base_dir().path_join("launch-result.json")
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop-stay-open": state_path})
	launcher.pending_profile = "profile"
	check(UpdateJsonFile.write(result_path, {"profile": "profile", "status": "failed", "exit_code": 74}), "GPU reset result")
	launcher.poll()
	check_equal(launcher.error_message, "The game stopped: GPU reset.", "agreed viewer exit code")
	check_equal(launcher.locked_profile(), "", "profile unlocked")
	DirAccess.remove_absolute(result_path)
	DirAccess.remove_absolute(state_path.get_base_dir())


## Far above any id the OS hands out, so no process has it.
const NO_SUCH_PROCESS: int = 2147483000


func _pending_launch(pid: int) -> GameLauncher:
	var state_path: String = "user://test-pending-state/game-running.json"
	DirAccess.make_dir_recursive_absolute(state_path.get_base_dir())
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop-stay-open": state_path})
	launcher.pending_profile = "profile"
	if pid > 0:
		UpdateJsonFile.write(state_path.get_base_dir().path_join(GameLauncher.PENDING_FILE), {"profile": "profile", "pid": pid})
	return launcher


func _clean_pending_state() -> void:
	for name: String in [GameLauncher.PENDING_FILE, "launch-result.json", "game-running.json"]:
		DirAccess.remove_absolute("user://test-pending-state/" + name)
	DirAccess.remove_absolute("user://test-pending-state")


func test_game_killed_before_result_releases_profile_with_a_note() -> void:
	var launcher: GameLauncher = _pending_launch(NO_SUCH_PROCESS)
	launcher.poll()
	check_equal(launcher.locked_profile(), "", "dead process, no files: unlocked")
	check_equal(launcher.error_message, "The game closed before it finished starting.", "plain note")
	_clean_pending_state()


func test_slow_start_stays_locked_while_the_process_lives() -> void:
	var launcher: GameLauncher = _pending_launch(OS.get_process_id())
	launcher.poll()
	check_equal(launcher.locked_profile(), "profile", "live process: still starting")
	check_equal(launcher.error_message, "", "no note")
	_clean_pending_state()
	var unknown: GameLauncher = _pending_launch(0)
	unknown.poll()
	check_equal(unknown.locked_profile(), "profile", "no process named yet: keep waiting")
	_clean_pending_state()


func test_dead_process_does_not_override_a_written_result() -> void:
	var launcher: GameLauncher = _pending_launch(NO_SUCH_PROCESS)
	var folder: String = "user://test-pending-state/"
	check(UpdateJsonFile.write(folder + "launch-result.json", {"profile": "profile", "status": "finished", "exit_code": 0}), "result")
	launcher.poll()
	check_equal(launcher.locked_profile(), "", "result releases")
	check_equal(launcher.error_message, "", "clean exit: no note")
	_clean_pending_state()


func test_update_handoff_uses_native_parent_and_correct_fallback() -> void:
	var path: String = "user://test-update-action.json"
	var launcher: GameLauncher = GameLauncher.new({"--eawr-launch-loop": path})
	check(launcher.handoff_update("runtime", ["--headless", "--script", "helper"]), "native handoff published")
	check_equal(UpdateJsonFile.read(path), {"action": "apply-update", "executable": "runtime",
		"arguments": ["--headless", "--script", "helper"]}, "native restart command")
	launcher.pending_profile = "starting"
	check(not launcher.handoff_update("runtime", ["helper"]), "no update during launch")
	var args: PackedStringArray = UpdateApply.helper_arguments("updates", 123, "new/EAWR.exe", ["--mods"],
		["--mods"], "old/EAWR.exe")
	check_equal(args[args.find("--old-exe") + 1], "old/EAWR.exe", "fallback stays in the old version")
	check_equal(args[args.find("--exe") + 1], "new/EAWR.exe", "new session starts through native containment")
	DirAccess.remove_absolute(path)


func test_running_panel_shows_force_close_only_for_hung_session() -> void:
	var path: String = "user://test-watchdog-panel.json"
	var watchdog: SessionWatchdog = SessionWatchdog.new({"--eawr-watchdog": path, "--eawr-watchdog-token": "panel"})
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	var panel: RunningPanel = RunningPanel.new()
	panel.bind(model, watchdog)
	check(panel.force_button.visible and panel.force_button.disabled, "healthy session: Force close is shown but disabled")
	check(not panel.warning.visible, "healthy session: no warning line")
	check(UpdateJsonFile.write(path, {"version": 1, "token": "panel", "hung": true}), "hung status")
	panel.render()
	check(panel.force_button.visible and not panel.force_button.disabled and panel.warning.visible, "hung window: Force close enabled with its warning, even without instance rows")
	panel.force_button.pressed.emit()
	check(panel.force_button.disabled and watchdog.closing, "force request sent and button disabled")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute("user://force-close.json")
	panel.free()


func test_healthy_loading_paused_and_minimized_sessions_never_offer_force_close() -> void:
	var folder: String = "user://test-healthy-watchdog"
	DirAccess.make_dir_recursive_absolute(folder)
	var path: String = folder.path_join("watchdog.json")
	var request: String = folder.path_join("force-close.json")
	var watchdog: SessionWatchdog = SessionWatchdog.new({"--eawr-watchdog": path, "--eawr-watchdog-token": "healthy"})
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	var panel: RunningPanel = RunningPanel.new()
	panel.bind(model, watchdog)
	for state: String in ["loading-cache-build", "paused", "minimized"]:
		check(UpdateJsonFile.write(path, {"version": 1, "token": "healthy", "hung": false}), "healthy native status")
		# Native tests hold each real window in this state for 12 seconds. Advancing the UI clock
		# independently proves elapsed time alone cannot invent a warning or request a kill.
		for second: int in range(30):
			panel._process(1.0)
			check(not watchdog.hung and not watchdog.closing, "%s remains healthy at second %d" % [state, second])
			check(panel.force_button.disabled and not panel.warning.visible, "%s offers no Force close" % state)
			check(not FileAccess.file_exists(request), "%s creates no force request" % state)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)
	panel.free()


func test_running_strip_is_one_line_with_divider_and_secondary_button() -> void:
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	var panel: RunningPanel = RunningPanel.new()
	panel.bind(model, null)
	check(panel.get_child(0) is HSeparator, "thin divider above the strip")
	check_equal(panel.summary.text, "No games running.", "idle line")
	check(panel.force_button.visible and panel.force_button.disabled, "no supervisor: Force close shown, disabled")
	check_equal(panel.force_button.get_parent(), panel.row, "Force close on the strip's row")
	check_equal(panel.force_button.get_index(), panel.row.get_child_count() - 1, "Force close stays at the far right")
	check(panel.find_child("CleanInstances", true, false) == null, "Clean instance folders is no longer on the Running strip")
	panel.free()


func test_linux_supervisor_status_uses_windows_prompt_contract() -> void:
	var watchdog: SessionWatchdog = SessionWatchdog.new({"--eawr-watchdog": "user://linux-status.json", "--eawr-watchdog-token": "session"})
	watchdog.accept_status({"version": 1, "token": "session", "hung": true, "prompt": false})
	check(not watchdog.hung, "a short stall does not enable Force close")
	watchdog.accept_status({"version": 1, "token": "wrong", "hung": true, "prompt": true})
	check(not watchdog.hung, "another session cannot report a hang")
	watchdog.accept_status({"version": 1, "token": "session", "hung": true, "prompt": true})
	check(watchdog.hung, "the sustained authenticated prompt enables Force close")

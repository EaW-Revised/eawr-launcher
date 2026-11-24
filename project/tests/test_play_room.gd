extends TestCase
## #8382: on one monitor Play minimizes the manager; it comes back by itself when the game(s) it minimized for exit.


func test_restores_once_the_game_it_minimized_for_exits() -> void:
	var room: PlayRoom = PlayRoom.new()
	var running: Dictionary = {"primary": true}
	var is_running: Callable = func(game: Variant) -> bool: return running.get(game, false) == true
	check(not room.restore_due(is_running), "nothing minimized by Play: nothing to restore")
	room.minimized_for("primary", false)
	check(room.waiting(), "waits for the game")
	check(not room.restore_due(is_running), "the game still runs: stays minimized")
	running["primary"] = false
	check(room.restore_due(is_running), "the game exited: restore")
	check_equal(room.restore_mode(), Window.MODE_WINDOWED, "to the windowed mode it had")
	check(not room.restore_due(is_running), "only once")


func test_waits_for_every_game_it_minimized_for_and_keeps_maximized() -> void:
	var room: PlayRoom = PlayRoom.new()
	var running: Dictionary = {"primary": true, 4242: true}
	var is_running: Callable = func(game: Variant) -> bool: return running.get(game, false) == true
	room.minimized_for("primary", true)
	room.minimized_for(4242, true)
	running["primary"] = false
	check(not room.restore_due(is_running), "an extra instance it minimized for still runs")
	running[4242] = false
	check(room.restore_due(is_running), "the last one exited")
	check_equal(room.restore_mode(), Window.MODE_MAXIMIZED, "back to maximized")


func test_launcher_reports_whether_its_own_game_still_runs() -> void:
	var launcher: GameLauncher = GameLauncher.new({})
	check_equal(launcher.call("_game_running", "primary"), false, "no game started: the primary does not run")
	launcher.pending_profile = "alpha"
	check_equal(launcher.call("_game_running", "primary"), true, "the launch loop's game is starting or running")
	launcher.poll()
	check(not launcher.room.waiting(), "polling without a Play minimize restores nothing")

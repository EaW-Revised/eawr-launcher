extends TestCase
## Regression (owner 12-22, "the launcher keeps opening maximised"): PowerToys FancyZones moved the launcher to the
## game's last zone right after it opened, because both are the same engine file. The stored rectangle was right every
## time, which is why the earlier tests of the stored rectangle never saw it. These run the real restore() and then
## move the window the way such a program does.

const GAME_ZONE: Rect2i = Rect2i(1227, 31, 2558, 1360)
const OWN: Rect2i = Rect2i(1737, 390, 1574, 879)

var _path: String = ""


func _env(platform: String = "Windows") -> Dictionary:
	var usable: Array[Rect2i] = [Rect2i(0, 0, 5120, 1392)]
	var monitors: Array[Rect2i] = [Rect2i(0, 0, 5120, 1440)]
	return {"usable": usable, "monitors": monitors, "primary": 0, "scale": 1.0, "platform": platform}


## A launcher window restored to `rect`, as at a start.
func _opened(rect: Rect2i, maximized: bool = false, platform: String = "Windows") -> Window:
	_path = "user://test-start-place-%s.json" % Crypto.new().generate_random_bytes(6).hex_encode()
	var names: LayerNames = LayerNames.new(_path)
	MainWindowGeometry.remember(names, rect, false)
	if maximized:
		MainWindowGeometry.remember(names, rect, true)
	var window: Window = Window.new()
	MainWindowGeometry.restore(window, names, "user://no-such-game-folder", _env(platform))
	return window


func _done(window: Window) -> void:
	window.free()
	DirAccess.remove_absolute(_path)


func _move(window: Window, rect: Rect2i) -> void:
	window.mode = Window.MODE_WINDOWED
	window.position = rect.position
	window.size = rect.size


func _rect(window: Window) -> Rect2i:
	return Rect2i(window.position, window.size)


## Looks at the window every 20 ms, as the frames do.
func _frames(window: Window, from_msec: int, to_msec: int) -> void:
	var guard: StartPlaceGuard = StartPlaceGuard.of(window)
	if not check(guard != null, "the opened window is watched"):
		return
	for now: int in range(from_msec, to_msec, 20):
		guard.tick(now)


func test_a_zone_tool_that_moves_the_opening_launcher_does_not_keep_it() -> void:
	# The owner's five starts of 12-22: his own rectangle at start, the game's zone within a second.
	var window: Window = _opened(OWN)
	check_equal(_rect(window), OWN, "restored to its own place")
	_frames(window, 0, 400)
	_move(window, GAME_ZONE)
	_frames(window, 400, 1000)
	check_equal(_rect(window), OWN, "back at its own place after the tool moved it")
	_done(window)


func test_a_move_before_the_first_frame_counts_too() -> void:
	var window: Window = _opened(OWN)
	_move(window, GAME_ZONE)
	_frames(window, 9000, 9400)
	check_equal(_rect(window), OWN, "a slow start does not use the watch up")
	_done(window)


func test_a_maximized_launcher_moved_to_a_zone_is_maximized_again() -> void:
	var window: Window = _opened(OWN, true)
	check_equal(window.mode, Window.MODE_MAXIMIZED, "restored maximized")
	_frames(window, 0, 400)
	_move(window, GAME_ZONE)
	_frames(window, 400, 1000)
	check_equal(window.mode, Window.MODE_MAXIMIZED, "maximized again")
	_done(window)


func test_a_second_jump_wins() -> void:
	var window: Window = _opened(OWN)
	_frames(window, 0, 200)
	_move(window, GAME_ZONE)
	_frames(window, 200, 600)
	_move(window, GAME_ZONE)
	_frames(window, 600, 1200)
	check_equal(_rect(window), GAME_ZONE, "put back only once")
	_done(window)


func test_a_drag_by_the_player_is_left_alone() -> void:
	var window: Window = _opened(OWN)
	for step: int in 4:
		_move(window, Rect2i(OWN.position + Vector2i(60 * step, 10 * step), OWN.size))
		_frames(window, step * 40, step * 40 + 40)
	var dragged: Rect2i = _rect(window)
	_frames(window, 200, 1500)
	check_equal(_rect(window), dragged, "stays where the player dragged it")
	_done(window)


func test_the_players_own_maximize_and_restore_are_left_alone() -> void:
	var window: Window = _opened(OWN)
	_frames(window, 0, 200)
	window.mode = Window.MODE_MAXIMIZED
	_frames(window, 200, 1000)
	check_equal(window.mode, Window.MODE_MAXIMIZED, "maximized by the player")
	_done(window)
	window = _opened(OWN, true)
	_frames(window, 0, 200)
	_move(window, OWN)
	_frames(window, 200, 1000)
	check_equal(window.mode, Window.MODE_WINDOWED, "restored by the player")
	check_equal(_rect(window), OWN, "to the launcher's own place")
	_done(window)


func test_the_watch_ends() -> void:
	var window: Window = _opened(OWN)
	_frames(window, 0, StartPlaceGuard.WATCH_MSEC + 100)
	_move(window, GAME_ZONE)
	_frames(window, StartPlaceGuard.WATCH_MSEC + 100, StartPlaceGuard.WATCH_MSEC + 1000)
	check_equal(_rect(window), GAME_ZONE, "a later move, with a zone key for example, is the player's")
	_done(window)


func test_only_on_windows() -> void:
	# A tiling desktop on Linux places windows itself; the launcher does not argue with it.
	var window: Window = _opened(OWN, false, "Linux")
	check(StartPlaceGuard.of(window) == null, "no watch on Linux")
	_done(window)


func test_the_watch_runs_on_frames_and_lets_go_of_the_window() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var window: Window = tree.root
	StartPlaceGuard.watch(window, _rect(window), false, "Windows")
	var guard: StartPlaceGuard = StartPlaceGuard.of(window)
	check(tree.process_frame.is_connected(guard._on_frame), "looks every frame")
	guard.done = true
	guard._on_frame()
	check(not tree.process_frame.is_connected(guard._on_frame), "stops looking")
	check(StartPlaceGuard.of(window) == null, "and is gone")

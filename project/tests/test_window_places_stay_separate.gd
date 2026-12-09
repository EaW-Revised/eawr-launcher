extends TestCase
## Regression (owner 12-09, "the launcher opens in the window size of your GAME"): the launcher's window place and the
## game's are stored separately and neither overwrites the other. Earlier tests pinned plan() alone; these run the path
## that broke, with files on disk the way a real session leaves them: the game's own window files and the launcher's
## settings file in, the real restore() and save() on a window, and the files out again. Play -> the game quits and
## writes its place -> the launcher closes and writes its own -> the launcher reopens.

var _paths: Array[String] = []


func _env() -> Dictionary:
	# The owner's desktop: a 5120x1440 primary and a 2560x1440 monitor to its right, 48 px taskbars.
	var usable: Array[Rect2i] = [Rect2i(0, 0, 5120, 1392), Rect2i(5120, 0, 2560, 1392)]
	var monitors: Array[Rect2i] = [Rect2i(0, 0, 5120, 1440), Rect2i(5120, 0, 2560, 1440)]
	return {"usable": usable, "monitors": monitors, "primary": 0, "scale": 1.0}


func _unique(prefix: String, suffix: String = "") -> String:
	var path: String = "user://%s-%s%s" % [prefix, Crypto.new().generate_random_bytes(6).hex_encode(), suffix]
	_paths.append(path)
	return path


func _game_folder() -> String:
	var folder: String = _unique("test-game-folder")
	DirAccess.make_dir_recursive_absolute(folder)
	return folder


## What the game writes: the window place file at exit and the settings file with the size it asks for.
func _write_game(folder: String, position: Vector2i, size: Vector2i) -> void:
	_write(folder.path_join(GameWindowPlace.FILE), "eawr-window 1\nscreen=0,0,5120,1440\nposition=%d,%d\n" % [position.x, position.y])
	_write(folder.path_join(GameWindowPlace.SETTINGS_FILE), "eawr-settings 1\nvideo.windowed=1\nvideo.window_width=%d\nvideo.window_height=%d\n" % [size.x, size.y])


func _write(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _game_files(folder: String) -> String:
	return FileAccess.get_file_as_string(folder.path_join(GameWindowPlace.FILE)) + "|" + FileAccess.get_file_as_string(folder.path_join(GameWindowPlace.SETTINGS_FILE))


func _store() -> LayerNames:
	return LayerNames.new(_unique("test-launcher-settings", ".json"))


func _own(names: LayerNames) -> Dictionary:
	return ManagerState.object(names.ui_value(MainWindowGeometry.KEY))


func after_each_cleanup() -> void:
	for path: String in _paths:
		if DirAccess.dir_exists_absolute(path):
			for file_name: String in DirAccess.get_files_at(path):
				DirAccess.remove_absolute(path.path_join(file_name))
		DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(path + ".tmp")
	_paths.clear()


func test_play_quit_reopen_keeps_both_window_places_apart() -> void:
	var folder: String = _game_folder()
	var names: LayerNames = _store()
	MainWindowGeometry.remember(names, Rect2i(260, 120, 1300, 850), false)
	_write_game(folder, Vector2i(1227, 31), Vector2i(2560, 1440))
	# Start: the launcher is where the player left it, whatever the game's files say.
	var first: Window = Window.new()
	MainWindowGeometry.restore(first, names, folder, _env())
	check_equal(first.position, Vector2i(260, 120), "first start: the launcher's own position")
	check_equal(first.size, Vector2i(1300, 850), "first start: the launcher's own size")
	# Play: the game runs, moves and quits, and writes its place and size.
	_write_game(folder, Vector2i(40, 60), Vector2i(1900, 1000))
	var game_after: String = _game_files(folder)
	# The launcher closes: its own rectangle is stored, the game's files are not touched.
	MainWindowGeometry.save(first, names, folder, _env())
	check_equal(_own(names).get("w"), 1300.0, "closing stores the launcher's width")
	check_equal(_own(names).get("h"), 850.0, "closing stores the launcher's height")
	check_equal(_own(names).get("x"), 260.0, "closing stores the launcher's x")
	check_equal(_game_files(folder), game_after, "the launcher never writes the game's files")
	# Reopen from the file, as a new process: still its own rectangle.
	var reopened_names: LayerNames = LayerNames.new(names._path)
	var second: Window = Window.new()
	MainWindowGeometry.restore(second, reopened_names, folder, _env())
	check_equal(second.position, Vector2i(260, 120), "reopened: the launcher's own position, not the game's")
	check_equal(second.size, Vector2i(1300, 850), "reopened: the launcher's own size, not the game's")
	MainWindowGeometry.save(second, reopened_names, folder, _env())
	check_equal(_game_files(folder), game_after, "the game's files are untouched after a second session")
	first.free()
	second.free()
	after_each_cleanup()


func test_the_games_own_window_move_does_not_move_the_launcher() -> void:
	# The other direction: the game's place changes between sessions (the player drags or resizes the game); the
	# launcher keeps the rectangle it stored.
	var folder: String = _game_folder()
	var names: LayerNames = _store()
	MainWindowGeometry.remember(names, Rect2i(300, 200, 1100, 700), false)
	var places: Array[Rect2i] = [Rect2i(310, 210, 1100, 700), Rect2i(0, 0, 1900, 1000), Rect2i(2000, 100, 2560, 1440)]
	for game: Rect2i in places:
		_write_game(folder, game.position, game.size)
		var window: Window = Window.new()
		MainWindowGeometry.restore(window, names, folder, _env())
		MainWindowGeometry.save(window, names, folder, _env())
		var kept: Dictionary = _own(names)
		check_equal([kept.get("x"), kept.get("y"), kept.get("w"), kept.get("h")], [300.0, 200.0, 1100.0, 700.0],
			"the launcher's rectangle after the game moved to %s" % str(game.position))
		window.free()
	after_each_cleanup()


func test_a_stored_rectangle_that_is_the_games_window_is_not_restored() -> void:
	# The owner's file: window:main = 1227,31 2558x1360, the game's corner (position=1227,31) and its size fitted to
	# the work area. It is not a place the player gave the launcher.
	var folder: String = _game_folder()
	var names: LayerNames = _store()
	names.set_ui_value(MainWindowGeometry.KEY, {"x": 1227, "y": 31, "w": 2558, "h": 1360, "max": false})
	_write_game(folder, Vector2i(1227, 31), Vector2i(2560, 1440))
	var window: Window = Window.new()
	MainWindowGeometry.restore(window, names, folder, _env())
	check_equal(window.size, Vector2i(1200, 800), "the launcher starts at its own default size, not the game's")
	check(window.position.x >= 5120, "and on the monitor the game does not use")
	MainWindowGeometry.save(window, names, folder, _env())
	check_equal(_own(names).get("w"), 1200.0, "closing replaces the bad value with the launcher's own width")
	check_equal(_own(names).get("h"), 800.0, "closing replaces the bad value with the launcher's own height")
	window.free()
	after_each_cleanup()


func test_a_window_that_took_the_games_rectangle_is_not_stored() -> void:
	var folder: String = _game_folder()
	var names: LayerNames = _store()
	MainWindowGeometry.remember(names, Rect2i(260, 120, 1300, 850), false)
	_write_game(folder, Vector2i(1227, 31), Vector2i(2560, 1440))
	var window: Window = Window.new()
	window.position = Vector2i(1227, 31)
	window.size = Vector2i(2558, 1360)
	MainWindowGeometry.save(window, names, folder, _env())
	check_equal([_own(names).get("x"), _own(names).get("w")], [260.0, 1300.0], "the earlier own rectangle is kept")
	window.free()
	after_each_cleanup()


func test_the_games_corner_alone_with_a_different_size_is_the_launchers_own_place() -> void:
	# Not a false alarm: a launcher the player put at the game's corner but at its own, much smaller size is its own place.
	var game: Dictionary = {"position": Vector2i(1227, 31), "size": Vector2i(2560, 1440)}
	check(MainWindowGeometry.looks_like_game(Rect2i(1227, 31, 2558, 1360), game), "the owner's rectangle")
	check(MainWindowGeometry.looks_like_game(Rect2i(1227, 31, 2560, 1440), game), "the asked size itself")
	check(not MainWindowGeometry.looks_like_game(Rect2i(1227, 31, 1300, 850), game), "same corner, own size")
	check(not MainWindowGeometry.looks_like_game(Rect2i(1228, 31, 2558, 1360), game), "another corner")
	check(not MainWindowGeometry.looks_like_game(Rect2i(1227, 31, 3000, 1360), game), "bigger than the game asks")
	check(not MainWindowGeometry.looks_like_game(Rect2i(1227, 31, 2558, 1360), {}), "no game information")
	check(not MainWindowGeometry.looks_like_game(Rect2i(1227, 31, 2558, 1360), {"position": null, "size": Vector2i()}), "the game never ran")
	check(MainWindowGeometry.looks_like_game(Rect2i(1227, 31, 900, 600), {"position": Vector2i(1227, 31), "size": Vector2i()}),
		"a game with a place but no size: the corner decides")


func test_game_place_files_are_read_as_the_game_writes_them() -> void:
	check_equal(GameWindowPlace.parse_position("eawr-window 1\nscreen=0,0,5120,1440\nposition=1227,31\n"), Vector2i(1227, 31), "position")
	check_equal(GameWindowPlace.parse_position("eawr-window 1\r\nscreen=0,0,5120,1440\r\nposition=-8,31\r\n"), Vector2i(-8, 31), "CRLF, negative")
	for bad: String in ["", "eawr-window 2\nposition=1,2\n", "eawr-window 1\nscreen=0,0,1,1\n", "eawr-window 1\nposition=1\n", "eawr-window 1\nposition=a,b\n"]:
		check_equal(GameWindowPlace.parse_position(bad), null, "no position for " + bad.c_escape())
	check_equal(GameWindowPlace.parse_size("eawr-settings 1\nvideo.window_width=2560\nvideo.window_height=1440\n"), Vector2i(2560, 1440), "size")
	check_equal(GameWindowPlace.parse_size("video.window_width=2560\n"), Vector2i(), "a missing height")
	check_equal(GameWindowPlace.parse_size("video.window_width=0\nvideo.window_height=1440\n"), Vector2i(), "a zero width")
	var folder: String = _game_folder()
	check_equal(GameWindowPlace.place(folder), {"position": null, "size": Vector2i()}, "an empty folder")
	_write_game(folder, Vector2i(5, 6), Vector2i(1000, 640))
	check_equal(GameWindowPlace.place(folder), {"position": Vector2i(5, 6), "size": Vector2i(1000, 640)}, "both files")
	after_each_cleanup()


func test_the_window_rectangle_is_traced_for_the_next_time() -> void:
	var line: String = WindowTrace.describe("size", Vector2i(1227, 31), Vector2i(2558, 1360), 0, false, true)
	check_equal(line, "eawr-mods: window size rect=1227,31,2558x1360 mode=0 focused=false game=true", "the trace line")
	var idle: String = IdleDiagnostics.format(60.0, 240, 30, {"mode": "unattended", "rect": WindowTrace.rect_text(Vector2i(260, 120), Vector2i(1300, 850))})
	check(idle.ends_with(" window=260,120,1300x850"), "the idle line ends with the window rectangle")
	check(not IdleDiagnostics.format(60.0, 240, 30, {}).contains("window="), "and stays as before without one")

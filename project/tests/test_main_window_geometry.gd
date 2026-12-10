extends TestCase
## The manager window keeps its own size: default 1560x840 on a first run, its own settings key, clamped to
## the visible screen area, and no influence from the game's window setting in either direction.

const SCREEN: Rect2i = Rect2i(0, 0, 1920, 1040)
const SECOND: Rect2i = Rect2i(1920, 0, 2560, 1400)


func _screens(list: Array[Rect2i] = [SCREEN]) -> Array[Rect2i]:
	return list


func _store() -> LayerNames:
	return LayerNames.new("user://test-window-%s.json" % Crypto.new().generate_random_bytes(6).hex_encode())


func _drop(names: LayerNames) -> void:
	DirAccess.remove_absolute(names._path)


func test_first_run_opens_at_the_default_size_centered() -> void:
	var result: Dictionary = MainWindowGeometry.plan(null, 1.0, _screens(), 0)
	check_equal(result["size"], Vector2i(1560, 840), "default size")
	check_equal(result["position"], Vector2i(180, 100), "centered on the primary screen")
	check_equal(result["maximized"], false, "not maximized")


func test_first_run_scales_with_dpi_and_never_below_one() -> void:
	var scaled: Dictionary = MainWindowGeometry.plan(null, 1.5, _screens(), 0)
	check_equal(scaled["size"], Vector2i(2340, 1260).min(SCREEN.size), "scaled default, fitted to the screen")
	var small: Dictionary = MainWindowGeometry.plan(null, 0.5, _screens(), 0)
	check_equal(small["size"], Vector2i(1560, 840), "a low reported DPI does not shrink the default")
	var wide: Array[Rect2i] = [Rect2i(0, 0, 3840, 2100)]
	var big: Dictionary = MainWindowGeometry.plan(null, 1.5, wide, 0)
	check_equal(big["size"], Vector2i(2340, 1260), "1560x840 logical at 150%")
	check_equal(big["position"], Vector2i(750, 420), "centered")


func test_controls_follow_the_desktop_scale_and_never_shrink() -> void:
	check_equal(MainWindowGeometry.ui_scale(2.0), 2.0, "a 2x Wayland screen draws the controls at 2x")
	check_equal(MainWindowGeometry.ui_scale(1.0), 1.0, "X11 reports 1.0: unchanged")
	check_equal(MainWindowGeometry.ui_scale(0.0), 1.0, "an unknown scale keeps 1.0")


func test_first_run_uses_the_primary_screen() -> void:
	var screens: Array[Rect2i] = [SCREEN, SECOND]
	var result: Dictionary = MainWindowGeometry.plan(null, 1.0, screens, 1)
	check_equal(result["position"], Vector2i(1920 + 500, 280), "centered on the primary (second) screen")


func test_malformed_saved_values_mean_first_run() -> void:
	var first: Dictionary = MainWindowGeometry.plan(null, 1.0, _screens(), 0)
	for bad: Variant in ["text", 5, [1, 2], {}, {"x": 1, "y": 2, "w": "wide", "h": 800}, {"x": 1, "y": 2, "w": 0, "h": 800},
			{"x": 1, "y": 2, "w": 1200}]:
		check_equal(MainWindowGeometry.plan(bad, 1.0, _screens(), 0), first, "falls back for " + var_to_str(bad))


func test_saved_rectangle_is_restored_and_clamped() -> void:
	var saved: Dictionary = {"x": 100.0, "y": 50.0, "w": 1300.0, "h": 600.0, "max": false}
	var result: Dictionary = MainWindowGeometry.plan(saved, 2.0, _screens(), 0)
	check_equal(result["size"], Vector2i(1300, 600), "saved size wins and is not scaled again")
	check_equal(result["position"], Vector2i(100, 50), "saved position")
	var too_big: Dictionary = MainWindowGeometry.plan({"x": 0, "y": 0, "w": 5000, "h": 4000}, 1.0, _screens(), 0)
	check_equal(too_big["size"], SCREEN.size, "larger than the screen: shrunk to it")
	var tiny: Dictionary = MainWindowGeometry.plan({"x": 0, "y": 0, "w": 10, "h": 10}, 1.0, _screens(), 0)
	check_equal(tiny["size"], MainWindowGeometry.MIN_SIZE, "never below the minimum")
	var edge: Dictionary = MainWindowGeometry.plan({"x": 1500, "y": 900, "w": 800, "h": 500}, 1.0, _screens(), 0)
	check_equal(edge["position"], Vector2i(660, 540), "pulled back inside the screen after widening to the minimum")


func test_off_screen_position_is_replaced_by_the_centered_default_position() -> void:
	# The monitor it was on is gone: only the primary screen is left.
	var result: Dictionary = MainWindowGeometry.plan({"x": 2500, "y": 300, "w": 1300, "h": 700}, 1.0, _screens(), 0)
	check_equal(result["size"], Vector2i(1300, 700), "size kept")
	check_equal(result["position"], Vector2i(310, 170), "centered on the primary screen")
	var barely: Dictionary = MainWindowGeometry.plan({"x": 1900, "y": 300, "w": 1300, "h": 700}, 1.0, _screens(), 0)
	check_equal(barely["position"], Vector2i(310, 170), "20 px visible is not visible")


func test_multi_monitor_keeps_the_window_on_its_screen() -> void:
	var screens: Array[Rect2i] = [SCREEN, SECOND]
	var saved: Dictionary = {"x": 2500, "y": 100, "w": 1300, "h": 800}
	var result: Dictionary = MainWindowGeometry.plan(saved, 1.0, screens, 0)
	check_equal(result["position"], Vector2i(2500, 100), "stays on the second monitor")
	var straddle: Dictionary = MainWindowGeometry.plan({"x": 1700, "y": 100, "w": 1300, "h": 800}, 1.0, screens, 0)
	check_equal(straddle["position"], Vector2i(1920, 100), "moved fully onto the screen showing most of it")
	check_equal(straddle["size"], Vector2i(1300, 800), "size untouched")
	var smaller: Array[Rect2i] = [Rect2i(0, 0, 1280, 720)]
	var shrunk: Dictionary = MainWindowGeometry.plan({"x": 2500, "y": 100, "w": 1800, "h": 1200}, 1.0, smaller, 0)
	check_equal(shrunk["size"], Vector2i(1280, 720), "resolution dropped: fitted to the screen")
	check_equal(shrunk["position"], Vector2i(0, 0), "and placed on it")


func test_no_screens_reported_still_gives_a_usable_window() -> void:
	var none: Array[Rect2i] = []
	var result: Dictionary = MainWindowGeometry.plan(null, 1.0, none, 0)
	check_equal(result["size"], Vector2i(1560, 840), "default size")


func test_maximized_flag_round_trips() -> void:
	var result: Dictionary = MainWindowGeometry.plan({"x": 10, "y": 10, "w": 1300, "h": 600, "max": true}, 1.0, _screens(), 0)
	check_equal(result["maximized"], true, "maximized again")
	check_equal(result["size"], Vector2i(1300, 600), "restore rectangle kept")


func test_remember_uses_its_own_key_and_leaves_other_settings_alone() -> void:
	var names: LayerNames = _store()
	names.set_ui_value("split:records", 300)
	names.set_ui_value(RecordsPopOut.KEY, {"x": 1, "y": 2, "w": 1000, "h": 640})
	check(MainWindowGeometry.KEY != RecordsPopOut.KEY, "not the pop-out's key")
	MainWindowGeometry.remember(names, Rect2i(40, 60, 1300, 700), false)
	check_equal(ManagerState.object(names.ui_value(MainWindowGeometry.KEY)).get("w"), 1300.0, "stored under its own key")
	check_equal(names.ui_value("split:records"), 300.0, "other keys untouched")
	check_equal(ManagerState.object(names.ui_value(RecordsPopOut.KEY)).get("w"), 1000.0, "pop-out untouched")
	MainWindowGeometry.remember(names, Rect2i(0, 0, 1, 1), true)
	var kept: Dictionary = ManagerState.object(names.ui_value(MainWindowGeometry.KEY))
	check_equal(kept.get("max"), true, "maximized flag stored")
	check_equal(kept.get("w"), 1300.0, "maximizing keeps the restore rectangle")
	var reopened: LayerNames = LayerNames.new(names._path)
	var plan: Dictionary = MainWindowGeometry.plan(reopened.ui_value(MainWindowGeometry.KEY), 1.0, _screens(), 0)
	check_equal(plan["size"], Vector2i(1300, 700), "survives a restart")
	_drop(names)


func test_start_size_ignores_any_game_window_setting() -> void:
	# A settings file that also holds game-looking window values: the launcher plan never reads them.
	var path: String = "user://test-window-%s.json" % Crypto.new().generate_random_bytes(6).hex_encode()
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"video": {"window_width": 3000, "window_height": 1700, "windowed": 1},
		"video.window_width": 3000, "video.window_height": 1700, "ui": {"window:game": {"x": 0, "y": 0, "w": 3000, "h": 1700}}}))
	file.close()
	var names: LayerNames = LayerNames.new(path)
	var result: Dictionary = MainWindowGeometry.plan(names.ui_value(MainWindowGeometry.KEY), 1.0, _screens(), 0)
	check_equal(result["size"], Vector2i(1560, 840), "first run is the default, not the game's size")
	# And the other direction: saving the launcher's size writes nothing a game setting could pick up.
	MainWindowGeometry.remember(names, Rect2i(0, 0, 900, 600), false)
	var text: String = FileAccess.get_file_as_string(path)
	var document: Dictionary = ManagerState.object(JSON.parse_string(text))
	check_equal(document.get("video"), {"window_width": 3000.0, "window_height": 1700.0, "windowed": 1.0}, "game-looking values unchanged")
	check_equal(ManagerState.object(document.get("ui")).keys().has("window:main"), true, "own key written")
	_drop(names)


func test_two_monitors_first_run_opens_off_the_game_monitor() -> void:
	# #8382: a manager placed afresh with 2+ monitors does not open on the monitor the game last used.
	var screens: Array[Rect2i] = [SCREEN, SECOND]
	var elsewhere: Dictionary = MainWindowGeometry.plan({"x": 2500, "y": 100, "w": 1300, "h": 600}, 1.0, screens, 0, 0)
	check_equal(elsewhere["position"], Vector2i(2500, 100), "already on another monitor: its own place is kept")
	var first_run: Dictionary = MainWindowGeometry.plan(null, 1.0, screens, 0, 0)
	var first_position: Vector2i = first_run["position"]
	check_equal(first_position.x >= 1920, true, "first run with the game on the primary: the other monitor")
	var primary_other: Dictionary = MainWindowGeometry.plan(null, 1.0, screens, 0, 1)
	check_equal(primary_other["position"], Vector2i(180, 100), "game on the second monitor: the primary one, centred")
	var no_game: Dictionary = MainWindowGeometry.plan({"x": 100, "y": 50, "w": 1300, "h": 600}, 1.0, screens, 0)
	check_equal(no_game["position"], Vector2i(100, 50), "no game information: nothing moves")
	# Its own monitor is gone (saved on a third monitor left of the primary): placed afresh, so off the game's.
	var gone_own: Dictionary = MainWindowGeometry.plan({"x": -1500, "y": 50, "w": 1300, "h": 600}, 1.0, screens, 0, 0)
	check_equal(gone_own["size"], Vector2i(1300, 600), "size kept")
	var gone_position: Vector2i = gone_own["position"]
	check_equal(gone_position.x >= 1920, true, "and opens on the monitor the game does not use")


func test_two_monitors_restore_the_saved_place_also_on_the_game_monitor() -> void:
	# Owner, kit2 (0.1.34): the manager jumped to the other screen. A place the player gave it is kept at the next
	# start, also on the monitor the game last used.
	var screens: Array[Rect2i] = [SCREEN, SECOND]
	var saved: Dictionary = {"x": 100, "y": 50, "w": 1300, "h": 600}
	for avoid: int in [-1, 0, 1]:
		var result: Dictionary = MainWindowGeometry.plan(saved, 1.0, screens, 0, avoid)
		check_equal(result["position"], Vector2i(100, 50), "own place kept, game on screen %d" % avoid)
		check_equal(result["size"], Vector2i(1300, 600), "own size kept, game on screen %d" % avoid)
	var on_second: Dictionary = MainWindowGeometry.plan({"x": 2500, "y": 100, "w": 1300, "h": 600}, 1.0, screens, 0, 1)
	check_equal(on_second["position"], Vector2i(2500, 100), "the game's monitor is the second one: kept there too")
	var maximized: Dictionary = MainWindowGeometry.plan({"x": 100, "y": 50, "w": 1300, "h": 600, "max": true}, 1.0, screens, 0, 0)
	check_equal(maximized, {"position": Vector2i(100, 50), "size": Vector2i(1300, 600), "maximized": true},
		"maximized on the game's monitor: maximized there again")


func test_one_monitor_never_moves_the_window_for_the_game() -> void:
	var saved: Dictionary = {"x": 100, "y": 50, "w": 1300, "h": 600}
	check_equal(MainWindowGeometry.plan(saved, 1.0, _screens(), 0, 0), MainWindowGeometry.plan(saved, 1.0, _screens(), 0),
		"a single monitor ignores the game's monitor")
	var empty: Array[Rect2i] = []
	check_equal(MainWindowGeometry.plan(null, 1.0, empty, 0, 0)["size"], Vector2i(1560, 840), "no screens stays safe")


func test_game_monitor_is_found_among_the_monitors() -> void:
	var monitors: Array[Rect2i] = [Rect2i(0, 0, 1920, 1080), Rect2i(1920, 0, 2560, 1440)]
	check_equal(MainWindowGeometry.avoid_index(Rect2i(1920, 0, 2560, 1440), monitors, 0), 1, "exact monitor")
	check_equal(MainWindowGeometry.avoid_index(Rect2i(1920, 0, 3840, 2160), monitors, 0), 1, "same origin, new resolution")
	check_equal(MainWindowGeometry.avoid_index(Rect2i(5000, 0, 1920, 1080), monitors, 0), 0, "a monitor that is gone: the game opens on the primary")
	check_equal(MainWindowGeometry.avoid_index(Rect2i(), monitors, 1), 1, "the game never ran: its first start takes the primary monitor")
	var none: Array[Rect2i] = []
	check_equal(MainWindowGeometry.avoid_index(Rect2i(), none, 0), -1, "no monitors")


func test_game_window_place_reads_the_monitor_only() -> void:
	var text: String = "eawr-window 1\nscreen=1920,0,2560,1440\nposition=2400,200\n"
	check_equal(GameWindowPlace.parse(text), Rect2i(1920, 0, 2560, 1440), "the monitor line")
	check_equal(GameWindowPlace.parse(text.replace("\n", "\r\n")), Rect2i(1920, 0, 2560, 1440), "a CRLF file")
	for bad: String in ["", "eawr-window 2\nscreen=0,0,1920,1080\n", "eawr-window 1\n", "eawr-window 1\nscreen=0,0,1920\n",
			"eawr-window 1\nscreen=0,0,0,1080\n", "eawr-window 1\nscreen=a,b,c,d\n", "screen=0,0,1920,1080\n"]:
		check_equal(GameWindowPlace.parse(bad), Rect2i(), "no monitor for " + bad.c_escape())
	var folder: String = "user://test-game-place-%s" % Crypto.new().generate_random_bytes(6).hex_encode()
	DirAccess.make_dir_recursive_absolute(folder)
	check_equal(GameWindowPlace.monitor(folder), Rect2i(), "a missing file")
	var file: FileAccess = FileAccess.open(folder.path_join(GameWindowPlace.FILE), FileAccess.WRITE)
	file.store_string(text)
	file.close()
	check_equal(GameWindowPlace.monitor(folder), Rect2i(1920, 0, 2560, 1440), "read from the folder")
	DirAccess.remove_absolute(folder.path_join(GameWindowPlace.FILE))
	DirAccess.remove_absolute(folder)


func test_a_gone_game_monitor_keeps_the_manager_off_the_primary() -> void:
	# The game's saved monitor was unplugged: the game falls back to the monitor the engine creates it on, the
	# primary one, so a manager placed afresh avoids the primary as on a first run.
	var monitors: Array[Rect2i] = [Rect2i(0, 0, 1920, 1080), Rect2i(1920, 0, 2560, 1440)]
	var gone: Rect2i = Rect2i(-1920, 0, 1920, 1080)
	check_equal(MainWindowGeometry.avoid_index(gone, monitors, 1), 1, "the primary, whichever index it has")
	var screens: Array[Rect2i] = [SCREEN, SECOND]
	var start: Dictionary = MainWindowGeometry.plan(null, 1.0, screens, 0, MainWindowGeometry.avoid_index(gone, monitors, 0))
	var start_position: Vector2i = start["position"]
	check(start_position.x >= 1920, "a first start leaves the primary for the other monitor")
	var kept: Dictionary = MainWindowGeometry.plan({"x": 100, "y": 50, "w": 1300, "h": 600}, 1.0, screens, 0,
		MainWindowGeometry.avoid_index(gone, monitors, 0))
	check_equal(kept["position"], Vector2i(100, 50), "a saved place on the primary is kept")


func test_play_leaves_the_manager_window_alone() -> void:
	# Owner rule (#8555): when the game starts the launcher keeps its size, position, monitor and state: never moved,
	# enlarged, minimized or hidden. The Play path is pinned by source (it needs a real window); no window-state
	# call may exist anywhere in the Play code, and the 0.1.34 minimize entry points are gone.
	var main: String = FileAccess.get_file_as_string("res://src/main.gd")
	var start: int = main.find("func _play(")
	var stop: int = main.find("func _play_after_note")
	check(start >= 0 and stop > start, "found _play")
	var play: String = main.substr(start, stop - start)
	var extra_start: int = main.find("func _play_extra(")
	play += main.substr(extra_start, main.find("\nfunc ", extra_start + 10) - extra_start)
	for forbidden: String in ["MODE_MINIMIZED", "MODE_MAXIMIZED", ".mode =", ".position =", ".size =", ".hide()", ".visible =",
			"make_room", "room.", "request_attention", "move_to_foreground", "set_window"]:
		check(not play.contains(forbidden), "Play does not touch the window: " + forbidden)
	var launcher: String = FileAccess.get_file_as_string("res://src/manager/game_launcher.gd")
	for forbidden: String in ["MODE_MINIMIZED", "make_room", "PlayRoom", "window.mode"]:
		check(not launcher.contains(forbidden), "GameLauncher does not touch the window: " + forbidden)
	var geometry: String = FileAccess.get_file_as_string("res://src/ui/main_window_geometry.gd")
	check(not geometry.contains("MODE_MINIMIZED = ") and not geometry.contains("mode = Window.MODE_MINIMIZED"), "geometry never minimizes")
	check(not geometry.contains("func make_room") and not geometry.contains("func room_plan"), "no Play room API left")
	check(not FileAccess.file_exists("res://src/ui/play_room.gd"), "PlayRoom is gone")


## game#10209: a desktop as live_environment() reports it, with one screen and a title bar over the window.
func _desktop(usable: Vector2i, scale: float = 1.0) -> Dictionary:
	var screens: Array[Rect2i] = [Rect2i(Vector2i(), usable)]
	var monitors: Array[Rect2i] = [Rect2i(Vector2i(), usable + Vector2i(0, 40))]
	return {"usable": screens, "monitors": monitors, "primary": 0, "scale": scale, "title": 31}


## The real restore on a window; `saved` null is a first run. The game folder does not exist.
func _restored(saved: Variant, env: Dictionary) -> Dictionary:
	var names: LayerNames = _store()
	if saved != null:
		names.set_ui_value(MainWindowGeometry.KEY, saved)
	var window: Window = Window.new()
	MainWindowGeometry.restore(window, names, "user://test-no-game", env)
	var result: Dictionary = {"position": window.position, "size": window.size, "min": window.min_size}
	window.free()
	_drop(names)
	return result


func test_first_run_window_is_wide_and_stays_on_the_screen_with_its_title_bar() -> void:
	var full: Dictionary = _restored(null, _desktop(Vector2i(1920, 1040)))
	check_equal(full["size"], Vector2i(1560, 840), "1920x1080: the default")
	check_equal(full["position"], Vector2i(180, 115), "centred below the title bar")
	var scaled: Dictionary = _restored(null, _desktop(Vector2i(1920, 1040), 1.25))
	check_equal(scaled["size"], Vector2i(1920, 1009), "125%: fitted to the work area, title bar included")
	check_equal(scaled["position"], Vector2i(0, 31), "the title bar is on the screen")
	var laptop: Dictionary = _restored(null, _desktop(Vector2i(1366, 728)))
	check_equal(laptop["size"], Vector2i(1366, 697), "1366x768: the whole work area under the title bar")
	check_equal(laptop["position"], Vector2i(0, 31), "nothing off the screen")
	check_equal(laptop["min"], Vector2i(1260, 480), "and the minimum still fits there")


func test_a_saved_narrow_window_is_widened_to_the_minimum() -> void:
	# The reporter's window.
	var saved: Dictionary = {"x": 200, "y": 100, "w": 1008, "h": 826, "max": false}
	var widened: Dictionary = _restored(saved, _desktop(Vector2i(2560, 1400)))
	check_equal(widened["size"], Vector2i(1260, 826), "widened, height kept")
	check_equal(widened["position"], Vector2i(200, 100), "where the player left it")
	check_equal(widened["min"], Vector2i(1260, 480), "the player cannot make it narrower again")
	var right: Dictionary = _restored({"x": 900, "y": 100, "w": 1008, "h": 700}, _desktop(Vector2i(1920, 1040)))
	check_equal(right["position"], Vector2i(660, 100), "pulled back inside the screen")
	var tiny: Dictionary = _restored(saved, _desktop(Vector2i(1024, 728)))
	check_equal(tiny["size"], Vector2i(1024, 697), "a screen narrower than the minimum: fitted to it")
	check_equal(tiny["min"], Vector2i(1024, 480), "and the minimum does not push the window off it")
	var linux: Dictionary = _desktop(Vector2i(2560, 1400))
	linux["ui_scale"] = 1.5
	var hidpi: Dictionary = _restored(saved, linux)
	check_equal(hidpi["size"], Vector2i(1890, 826), "controls drawn at 1.5x need 1.5x the minimum")


func test_storable_clamps_to_the_work_area_and_skips_full_screen_look_alikes() -> void:
	# Hardening (#8852): what is stored is always a normal window inside one screen's work area.
	var ok: Variant = MainWindowGeometry.storable(Rect2i(100, 50, 900, 600), _screens())
	check_equal(ok, Rect2i(100, 50, 900, 600), "a normal rectangle is stored as is")
	var hanging: Variant = MainWindowGeometry.storable(Rect2i(1500, 900, 800, 500), _screens())
	check_equal(hanging, Rect2i(1120, 540, 800, 500), "pulled back inside the work area")
	check_equal(MainWindowGeometry.storable(Rect2i(0, 0, 1920, 1040), _screens()), null, "a whole work area is not stored")
	check_equal(MainWindowGeometry.storable(Rect2i(-8, -8, 2560, 1400), _screens()), null, "bigger than the screen is not stored")
	check_equal(MainWindowGeometry.storable(Rect2i(5000, 5000, 900, 600), _screens()), null, "off every screen is not stored")
	var two: Array[Rect2i] = [SCREEN, SECOND]
	check_equal(MainWindowGeometry.storable(Rect2i(2000, 100, 1200, 800), two), Rect2i(2000, 100, 1200, 800), "second screen kept")

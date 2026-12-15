extends TestCase
## The pop-out opens beside the main window, never over the load order, and a dialog that moves with the tabs
## is watched by the dimming overlay once.

const ONE: Rect2i = Rect2i(0, 0, 3840, 1040)
const LEFT: Rect2i = Rect2i(0, 0, 1920, 1040)
const RIGHT: Rect2i = Rect2i(1920, 0, 2560, 1400)
const MIN: Vector2i = Vector2i(560, 360)
const SIZE: Vector2i = Vector2i(1000, 700)


func _screens(list: Array[Rect2i]) -> Array[Rect2i]:
	return list


func test_room_on_the_right_puts_it_beside_the_list() -> void:
	var main: Rect2i = Rect2i(100, 60, 1200, 800)
	var place: Rect2i = WindowMemory.beside(main, SIZE, _screens([ONE]), MIN)
	check_equal(place, Rect2i(1300, 60, 1000, 700), "right of the main window, same top")
	check(not place.intersects(main), "the list stays visible")


func test_a_second_monitor_takes_it_when_the_right_is_full() -> void:
	var main: Rect2i = Rect2i(180, 100, 1560, 840)
	var place: Rect2i = WindowMemory.beside(main, SIZE, _screens([LEFT, RIGHT]), MIN)
	check_equal(place.position, Vector2i(1920, 0), "top of the other screen")
	check_equal(place.size, SIZE, "full size")
	check(not place.intersects(main), "does not touch the main window")


func test_a_main_window_on_the_right_screen_sends_it_left() -> void:
	var main: Rect2i = Rect2i(2000, 100, 2400, 1200)
	var place: Rect2i = WindowMemory.beside(main, SIZE, _screens([LEFT, RIGHT]), MIN)
	check(not place.intersects(main), "off the main window")
	check(LEFT.encloses(place), "on the first screen")


func test_one_screen_with_room_only_on_the_left() -> void:
	var main: Rect2i = Rect2i(1200, 60, 1200, 800)
	var screen: Rect2i = Rect2i(0, 0, 2400, 1040)
	var place: Rect2i = WindowMemory.beside(main, SIZE, _screens([screen]), MIN)
	check_equal(place, Rect2i(200, 60, 1000, 700), "left of the main window")


func test_little_room_shrinks_the_window_but_not_below_the_minimum() -> void:
	var main: Rect2i = Rect2i(0, 0, 1300, 900)
	var place: Rect2i = WindowMemory.beside(main, SIZE, _screens([LEFT]), MIN)
	check_equal(place, Rect2i(1300, 0, 620, 700), "the room that is left")
	check(not place.intersects(main), "still beside")


func test_a_screen_the_main_window_fills_falls_back_to_the_right_edge() -> void:
	var main: Rect2i = Rect2i(0, 0, 1900, 1000)
	var place: Rect2i = WindowMemory.beside(main, SIZE, _screens([LEFT]), MIN)
	check_equal(place, Rect2i(920, 0, 1000, 700), "right edge, the only place left")


func test_the_height_follows_the_screen() -> void:
	var main: Rect2i = Rect2i(100, 600, 1200, 400)
	var place: Rect2i = WindowMemory.beside(main, SIZE, _screens([ONE]), MIN)
	check_equal(place.position.y, 340, "moved up so the window stays on the screen")


func test_a_remembered_place_is_kept_off_the_list_and_replaced_on_it() -> void:
	var main: Rect2i = Rect2i(100, 60, 1200, 800)
	var screens: Array[Rect2i] = _screens([ONE])
	var kept: Rect2i = WindowMemory.place_for({"x": 2500, "y": 300}, main, SIZE, screens, MIN)
	check_equal(kept.position, Vector2i(2500, 300), "the player's own spot")
	var over: Rect2i = WindowMemory.place_for({"x": 400, "y": 100}, main, SIZE, screens, MIN)
	check_equal(over.position, Vector2i(1300, 60), "a spot over the list goes beside it")
	var gone: Rect2i = WindowMemory.place_for({"x": 9000, "y": 100}, main, SIZE, screens, MIN)
	check_equal(gone.position, Vector2i(1300, 60), "a spot off every screen goes beside the list")
	var none: Rect2i = WindowMemory.place_for(null, main, SIZE, screens, MIN)
	check_equal(none.position, Vector2i(1300, 60), "first pop-out")


func test_a_maximized_launcher_leaves_only_the_right_edge_and_drops_a_kept_spot() -> void:
	var main: Rect2i = Rect2i(0, 0, 3840, 1040)
	var screens: Array[Rect2i] = _screens([ONE])
	var place: Rect2i = WindowMemory.place_for({"x": 400, "y": 100}, main, SIZE, screens, MIN)
	check_equal(place, Rect2i(2840, 0, 1000, 700), "right edge of the one screen")
	check(ONE.encloses(place), "all on the screen")


func test_a_launcher_over_two_screens_never_gets_the_window_over_its_list() -> void:
	var main: Rect2i = Rect2i(1000, 100, 1800, 800)
	var place: Rect2i = WindowMemory.beside(main, SIZE, _screens([LEFT, RIGHT]), MIN)
	check(not place.intersects(main), "off the list: %s" % place)
	var saved: Rect2i = WindowMemory.place_for({"x": 2000, "y": 200}, main, SIZE, _screens([LEFT, RIGHT]), MIN)
	check(not saved.intersects(main), "a kept spot over the list is replaced: %s" % saved)


func test_a_saved_size_larger_than_the_screen_is_cut_to_it() -> void:
	var main: Rect2i = Rect2i(0, 60, 800, 800)
	var place: Rect2i = WindowMemory.place_for({"x": 2000, "y": 0}, main, Vector2i(3000, 2000), _screens([ONE]), MIN)
	check(ONE.encloses(place), "all of it on the screen: %s" % place)
	check_equal(place.size, Vector2i(3000, 1040), "size cut to the screen")


func test_a_saved_spot_over_the_screen_edge_is_pulled_back_in() -> void:
	var main: Rect2i = Rect2i(0, 60, 800, 800)
	var place: Rect2i = WindowMemory.place_for({"x": 3720, "y": 900}, main, SIZE, _screens([ONE]), MIN)
	check_equal(place, Rect2i(2840, 340, 1000, 700), "moved in so that all of it shows")


func test_the_compare_window_keeps_its_spot_inside_the_main_window() -> void:
	var screens: Array[Rect2i] = _screens([ONE])
	var saved: Dictionary = {"x": 400, "y": 100, "w": 900, "h": 600}
	var place: Rect2i = WindowMemory.embedded_place(saved, Vector2i(100, 60), Vector2i(1180, 720), screens, 0, MIN)
	check_equal(place, Rect2i(400, 100, 900, 600), "where the player left it, over the launcher")
	var first: Rect2i = WindowMemory.embedded_place(null, Vector2i(100, 60), Vector2i(1180, 720), screens, 0, MIN)
	check_equal(first.position, Vector2i(140, 100), "first time: in from the main window's corner")


func test_a_dialog_that_moves_with_the_tabs_is_watched_once() -> void:
	var host: Control = Control.new()
	var one: Node = Node.new()
	var two: Node = Node.new()
	host.add_child(one)
	host.add_child(two)
	var overlay: DimOverlay = DimOverlay.new()
	host.add_child(overlay)
	var dialog: AcceptDialog = AcceptDialog.new()
	one.add_child(dialog)
	overlay.watch(dialog)
	dialog.reparent(two, false)
	overlay.watch(dialog)
	check_equal(overlay._watched.size(), 1, "listed once")
	check_equal(dialog.visibility_changed.get_connections().size(), 1, "one visibility connection")
	host.free()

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

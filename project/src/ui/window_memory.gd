class_name WindowMemory
extends RefCounted
## Saves and restores the rectangle of a pop-out Window in the launcher settings. Positions are screen positions.

## Room kept above a window for its title bar.
const TITLE: int = 32


## The saved place if it still shows on a screen and does not cover the main window, otherwise beside the main window.
static func restore(window: Window, store: LayerNames, key: String, fallback: Vector2i) -> void:
	var root: Window = window.get_tree().root
	var saved: Variant = store.ui_value(key) if store != null else null
	var rect: Dictionary = saved if saved is Dictionary else {}
	var size: Vector2i = Vector2i(clampi(int(str(rect.get("w", fallback.x))), 400, 8000),
		clampi(int(str(rect.get("h", fallback.y))), 300, 8000))
	var screens: Array[Rect2i] = []
	for index: int in DisplayServer.get_screen_count():
		var usable: Rect2i = DisplayServer.screen_get_usable_rect(index)
		if usable.size.y > TITLE:
			screens.append(usable.grow_side(SIDE_TOP, -TITLE))
	var main: Rect2i = Rect2i(root.position, root.size)
	var position: Vector2i = Vector2i(root.position.x + main.size.x, root.position.y)
	if not screens.is_empty():
		var place: Rect2i = place_for(saved, main, size, screens, window.min_size)
		size = place.size
		position = place.position
	window.size = size
	window.position = position


## Where the pop-out goes. A remembered rectangle is kept when it shows on a screen and stays off the main window
## (the player put it there); anything else opens beside the main window so the list stays visible.
static func place_for(saved: Variant, main: Rect2i, size: Vector2i, screens: Array[Rect2i], minimum: Vector2i) -> Rect2i:
	if saved is Dictionary:
		var rect: Dictionary = saved
		if rect.has("x") and rect.has("y"):
			var kept: Rect2i = Rect2i(Vector2i(int(str(rect["x"])), int(str(rect["y"]))), size)
			if not kept.intersects(main) and _shows(kept, screens):
				return kept
	return beside(main, size, screens, minimum)


## Right of the main window on its own screen; else on another screen; else left of it; else squeezed into the room
## that is left (never below `minimum`); else, when the main window fills the screen, at the screen's right edge.
static func beside(main: Rect2i, size: Vector2i, screens: Array[Rect2i], minimum: Vector2i) -> Rect2i:
	if screens.is_empty():
		return Rect2i(main.end.x, main.position.y, size.x, size.y)
	var home: Rect2i = _screen_of(main, screens)
	var wide: Vector2i = Vector2i(mini(size.x, home.size.x), mini(size.y, home.size.y))
	var right_room: int = home.end.x - main.end.x
	var left_room: int = main.position.x - home.position.x
	if right_room >= wide.x:
		return Rect2i(Vector2i(main.end.x, _row(main.position.y, wide.y, home)), wide)
	var others: Array[Rect2i] = []
	for screen: Rect2i in screens:
		if screen != home:
			others.append(screen)
	others.sort_custom(func(a: Rect2i, b: Rect2i) -> bool:
		return absi(a.position.x - home.end.x) < absi(b.position.x - home.end.x))
	if not others.is_empty():
		var other: Rect2i = others[0]
		var fit: Vector2i = Vector2i(mini(size.x, other.size.x), mini(size.y, other.size.y))
		return Rect2i(Vector2i(other.position.x, _row(other.position.y, fit.y, other)), fit)
	if left_room >= wide.x:
		return Rect2i(Vector2i(main.position.x - wide.x, _row(main.position.y, wide.y, home)), wide)
	if right_room >= minimum.x:
		return Rect2i(Vector2i(main.end.x, _row(main.position.y, wide.y, home)), Vector2i(right_room, wide.y))
	if left_room >= minimum.x:
		return Rect2i(Vector2i(home.position.x, _row(main.position.y, wide.y, home)), Vector2i(left_room, wide.y))
	return Rect2i(Vector2i(home.end.x - wide.x, _row(main.position.y, wide.y, home)), wide)


static func _row(wanted: int, height: int, screen: Rect2i) -> int:
	return clampi(wanted, screen.position.y, maxi(screen.position.y, screen.end.y - height))


static func _screen_of(rect: Rect2i, screens: Array[Rect2i]) -> Rect2i:
	var centre: Vector2i = rect.get_center()
	var best: Rect2i = screens[0]
	var best_area: int = -1
	for screen: Rect2i in screens:
		if screen.has_point(centre):
			return screen
		var common: Rect2i = screen.intersection(rect)
		var area: int = common.size.x * common.size.y
		if area > best_area:
			best = screen
			best_area = area
	return best


## True when enough of the top strip of `rect` lies on a screen to grab and drag the window.
static func _shows(rect: Rect2i, screens: Array[Rect2i]) -> bool:
	var strip: Rect2i = Rect2i(rect.position, Vector2i(rect.size.x, TITLE))
	for screen: Rect2i in screens:
		var common: Rect2i = screen.intersection(strip)
		if common.size.x >= 120 and common.size.y > 0:
			return true
	return false


static func save(window: Window, store: LayerNames, key: String) -> void:
	if store != null:
		store.set_ui_value(key, {"x": window.position.x, "y": window.position.y, "w": window.size.x, "h": window.size.y})

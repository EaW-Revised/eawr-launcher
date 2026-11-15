class_name MainWindowGeometry
extends RefCounted
## The manager window's own size and position, kept in the launcher settings under KEY.
##
## Nothing here reads or writes the game's window setting, and the game never reads this key: the manager opens
## at its own size (DEFAULT_SIZE, scaled by the screen's DPI) the first time and then where the player left it.
## plan() is pure (saved value, scale and screen rectangles in, rectangle out) so the rules can be tested without
## a window; the visible screen area is the clamp on every start.

const KEY: String = "window:main"
const DEFAULT_SIZE: Vector2i = Vector2i(1200, 800)
const MIN_SIZE: Vector2i = Vector2i(640, 480)
## A restored rectangle has to show at least this much of itself on some screen, else it is placed afresh.
const MIN_VISIBLE: Vector2i = Vector2i(120, 80)


## Returns {"position": Vector2i, "size": Vector2i, "maximized": bool}. screens are the usable rectangles in
## pixels; primary indexes the one a first run centres on. saved is the stored value (anything: a malformed or
## missing value means first run).
static func plan(saved: Variant, scale: float, screens: Array[Rect2i], primary: int) -> Dictionary:
	var home: Rect2i = screens[clampi(primary, 0, screens.size() - 1)] if not screens.is_empty() else Rect2i(0, 0, 1920, 1080)
	var rect: Variant = _saved_rect(saved)
	if rect != null:
		var wanted: Rect2i = rect
		var target: Rect2i = _best_screen(wanted, screens)
		if target.has_area():
			var table: Dictionary = saved
			return {"position": _inside(wanted.position, wanted.size, target), "size": _fit(wanted.size, target),
				"maximized": table.get("max", false) == true}
		return _centered(wanted.size, home, false)
	var factor: float = maxf(scale, 1.0)
	return _centered(Vector2i(roundi(DEFAULT_SIZE.x * factor), roundi(DEFAULT_SIZE.y * factor)), home, false)


## Applies the saved (or default) geometry to window. A headless run keeps what the engine gave it.
static func restore(window: Window, store: LayerNames) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var screens: Array[Rect2i] = []
	for index: int in DisplayServer.get_screen_count():
		screens.append(DisplayServer.screen_get_usable_rect(index))
	var primary: int = DisplayServer.get_primary_screen()
	var scale: float = DisplayServer.screen_get_dpi(primary) / 96.0 if primary >= 0 else 1.0
	var saved: Variant = store.ui_value(KEY) if store != null else null
	var result: Dictionary = plan(saved, scale, screens, primary)
	var size: Vector2i = result["size"]
	var position: Vector2i = result["position"]
	window.mode = Window.MODE_WINDOWED
	window.size = size
	window.position = position
	if result["maximized"] == true:
		window.mode = Window.MODE_MAXIMIZED


## Stores the window's rectangle. A minimized window keeps the earlier value; a maximized one stores its
## restore rectangle through the earlier value and the max flag.
static func save(window: Window, store: LayerNames) -> void:
	if store == null or DisplayServer.get_name() == "headless" or window.mode == Window.MODE_MINIMIZED:
		return
	remember(store, Rect2i(window.position, window.size), window.mode == Window.MODE_MAXIMIZED)


## Writes the rectangle (only KEY, nothing else) unless unchanged. A maximized window keeps the earlier
## restore rectangle and sets the max flag; with none stored yet there is nothing to keep.
static func remember(store: LayerNames, rect: Rect2i, maximized: bool) -> void:
	var previous: Variant = store.ui_value(KEY)
	var value: Dictionary = {}
	if maximized:
		if not previous is Dictionary:
			return
		var earlier: Dictionary = previous
		value = earlier.duplicate()
		value["max"] = true
	else:
		value = {"x": rect.position.x, "y": rect.position.y, "w": rect.size.x, "h": rect.size.y, "max": false}
	if value != previous:
		store.set_ui_value(KEY, value)


static func _saved_rect(saved: Variant) -> Variant:
	if not saved is Dictionary:
		return null
	var table: Dictionary = saved
	for field: String in ["x", "y", "w", "h"]:
		if not (table.get(field) is float or table.get(field) is int):
			return null
	var width: int = int(str(table["w"]))
	var height: int = int(str(table["h"]))
	if width <= 0 or height <= 0:
		return null
	return Rect2i(int(str(table["x"])), int(str(table["y"])), maxi(width, MIN_SIZE.x), maxi(height, MIN_SIZE.y))


## The screen showing the most of rect, provided it shows MIN_VISIBLE of it; else an empty rectangle.
static func _best_screen(rect: Rect2i, screens: Array[Rect2i]) -> Rect2i:
	var best: Rect2i = Rect2i()
	var best_area: int = 0
	for screen: Rect2i in screens:
		var shown: Rect2i = rect.intersection(screen)
		if shown.size.x >= MIN_VISIBLE.x and shown.size.y >= MIN_VISIBLE.y and shown.get_area() > best_area:
			best = screen
			best_area = shown.get_area()
	return best


static func _fit(size: Vector2i, screen: Rect2i) -> Vector2i:
	return Vector2i(mini(size.x, screen.size.x), mini(size.y, screen.size.y))


static func _inside(position: Vector2i, size: Vector2i, screen: Rect2i) -> Vector2i:
	var fitted: Vector2i = _fit(size, screen)
	return Vector2i(clampi(position.x, screen.position.x, screen.end.x - fitted.x),
		clampi(position.y, screen.position.y, screen.end.y - fitted.y))


static func _centered(size: Vector2i, screen: Rect2i, maximized: bool) -> Dictionary:
	var fitted: Vector2i = _fit(size, screen)
	return {"position": screen.position + (screen.size - fitted) / 2, "size": fitted, "maximized": maximized}

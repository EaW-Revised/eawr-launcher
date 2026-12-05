class_name MainWindowGeometry
extends RefCounted
## The manager window's own size and position, kept in the launcher settings under KEY.
##
## Nothing here reads or writes the game's window setting, and the game never reads this key: the manager opens
## at its own size (DEFAULT_SIZE, scaled by the screen's DPI) the first time and then where the player left it.
## plan() is pure (saved value, scale and screen rectangles in, rectangle out) so the rules can be tested without
## a window; the visible screen area is the clamp on every start.
##
## The one thing taken from the game is WHICH MONITOR it last used (never its size or position), so that a first run
## with two or more monitors does not open on it (see GameWindowPlace). At Play the manager window is left alone:
## it is never moved, resized, minimized or hidden (owner rule, #8555), and it never moves itself to another monitor.

const KEY: String = "window:main"
const DEFAULT_SIZE: Vector2i = Vector2i(1200, 800)
const MIN_SIZE: Vector2i = Vector2i(900, 480)
## A restored rectangle has to show at least this much of itself on some screen, else it is placed afresh.
const MIN_VISIBLE: Vector2i = Vector2i(120, 80)


## Returns {"position": Vector2i, "size": Vector2i, "maximized": bool}. screens are the usable rectangles in
## pixels; primary indexes the one a first run centres on. saved is the stored value (anything: a malformed or
## missing value means first run). A saved rectangle still visible on a screen is the player's own place and stays
## there, also on the game's monitor; only a window placed afresh (first run, or its monitor gone) keeps off screen
## `avoid` (the monitor the game last used).
static func plan(saved: Variant, scale: float, screens: Array[Rect2i], primary: int, avoid: int = -1) -> Dictionary:
	var own: Dictionary = _own_plan(saved, scale, screens, primary)
	var rect: Variant = _saved_rect(saved)
	if rect is Rect2i:
		var wanted: Rect2i = rect
		if _best_screen(wanted, screens).has_area():
			return own
	return away_from(own, screens, primary, avoid)


## The scale the controls are drawn at on Linux: the desktop's scale where the engine reports one (Wayland, where the
## manager runs when it can), else 1.0 (X11 reports 1.0; its windows only grow by the DPI rule).
static func ui_scale(reported: float) -> float:
	return maxf(reported, 1.0)


## The manager's own rectangle, ignoring the game completely.
static func _own_plan(saved: Variant, scale: float, screens: Array[Rect2i], primary: int) -> Dictionary:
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


## With two or more screens, a rectangle placed afresh that sits mostly on screen `avoid` (the monitor the game last
## used) goes to another screen, centred, keeping its size (fitted); anything else, and any single-screen desktop, is unchanged.
## `result` is {"position", "size", "maximized"}; the other screen is the primary one unless that is the avoided one.
static func away_from(result: Dictionary, screens: Array[Rect2i], primary: int, avoid: int) -> Dictionary:
	if screens.size() < 2 or avoid < 0 or avoid >= screens.size():
		return result
	var position: Vector2i = result["position"]
	var size: Vector2i = result["size"]
	if _best_screen(Rect2i(position, size), screens) != screens[avoid]:
		return result
	var other: int = clampi(primary, 0, screens.size() - 1)
	if other == avoid:
		other = 1 if avoid == 0 else 0
	var maximized: bool = result["maximized"] == true
	return _centered(size, screens[other], maximized)


## The index of the screen to keep clear of: the monitor the game last used (its whole rectangle, from
## GameWindowPlace) among `monitors` (the whole rectangles, same order as the usable ones). Without a saved place,
## or when that monitor is gone, the game opens on its current monitor, which is where the engine creates the
## window: the primary screen, so that one. -1 only without monitors.
static func avoid_index(game_monitor: Rect2i, monitors: Array[Rect2i], primary: int) -> int:
	if monitors.is_empty():
		return -1
	if game_monitor.has_area():
		for index: int in monitors.size():
			if monitors[index] == game_monitor:
				return index
		for index: int in monitors.size():
			if monitors[index].position == game_monitor.position:
				return index
	return clampi(primary, 0, monitors.size() - 1)


static func _monitors() -> Array[Rect2i]:
	var monitors: Array[Rect2i] = []
	for index: int in DisplayServer.get_screen_count():
		monitors.append(Rect2i(DisplayServer.screen_get_position(index), DisplayServer.screen_get_size(index)))
	return monitors


## Applies the saved geometry to window where the player left it; a window placed afresh keeps off the monitor the
## game last used (game_folder is the game's user-data folder, read for that monitor only). A headless run keeps
## what the engine gave it.
static func restore(window: Window, store: LayerNames, game_folder: String = "") -> void:
	window.min_size = MIN_SIZE
	if DisplayServer.get_name() == "headless":
		return
	var screens: Array[Rect2i] = []
	for index: int in DisplayServer.get_screen_count():
		screens.append(DisplayServer.screen_get_usable_rect(index))
	var primary: int = DisplayServer.get_primary_screen()
	if OS.has_feature("linuxbsd"):
		# Wayland reports a fractional scale only for the main window's screen; a screen index is rounded up.
		var ui: float = ui_scale(DisplayServer.screen_get_scale(DisplayServer.SCREEN_OF_MAIN_WINDOW))
		window.content_scale_factor = ui
		window.min_size = Vector2i(roundi(MIN_SIZE.x * ui), roundi(MIN_SIZE.y * ui))
	var scale: float = DisplayServer.screen_get_dpi(primary) / 96.0 if primary >= 0 else 1.0
	var saved: Variant = store.ui_value(KEY) if store != null else null
	var avoid: int = avoid_index(GameWindowPlace.monitor(game_folder), _monitors(), primary)
	var result: Dictionary = plan(saved, scale, screens, primary, avoid)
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
	# Hardening (#8852): a full-screen window is never the manager's own place, and a stored rectangle is first
	# clamped to the work area of the screen showing it.
	if window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		return
	var maximized: bool = window.mode == Window.MODE_MAXIMIZED
	var rect: Rect2i = Rect2i(window.position, window.size)
	if not maximized:
		var screens: Array[Rect2i] = []
		for index: int in DisplayServer.get_screen_count():
			screens.append(DisplayServer.screen_get_usable_rect(index))
		var clamped: Variant = storable(rect, screens)
		if clamped == null:
			return
		rect = clamped
	remember(store, rect, maximized)


## The rectangle to store for a normal (windowed) manager window: clamped to the work area of the screen showing
## most of it. Null (store nothing, keep the earlier value) when no screen shows enough of it, or when it covers
## a whole work area (a borderless full-screen look-alike is not a place the player chose).
static func storable(rect: Rect2i, screens: Array[Rect2i]) -> Variant:
	var screen: Rect2i = _best_screen(rect, screens)
	if not screen.has_area():
		return null
	if rect.size.x >= screen.size.x and rect.size.y >= screen.size.y:
		return null
	return Rect2i(_inside(rect.position, rect.size, screen), _fit(rect.size, screen))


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

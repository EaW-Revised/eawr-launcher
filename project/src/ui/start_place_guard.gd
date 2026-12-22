class_name StartPlaceGuard
extends RefCounted
## Keeps a window where the launcher put it while other programs react to its opening (Windows only).
##
## Zone tools (PowerToys FancyZones, "Move newly created windows to their last known zone") remember a place per program
## file. The launcher and the game are the same engine file, so such a tool gives the launcher the game's last zone: the
## launcher starts at its own place and is moved to the game's a moment later (owner 12-22; it looks maximized). The
## stored rectangle is right all along, so no rule about storing or restoring it can prevent this.
##
## For WATCH_MSEC after the first frame, a window that was moved in one jump is put back, once. Left alone: a window that
## changes step by step (the player drags it), one the player maximized, minimized or restored, and a second jump.

const META: StringName = &"start_place_guard"
## Counted from the first frame, so that a slow start does not use it up. The tools act within about a second.
const WATCH_MSEC: int = 3000
## A jump has to stay this long; a drag that is still going on changes again before that.
const SETTLE_MSEC: int = 100
## This many different rectangles in a row are a drag, not a jump.
const DRAG_STEPS: int = 3

var done: bool = false
var _window: Window
var _rect: Rect2i
var _maximized: bool
var _until_msec: int = -1
var _seen: Rect2i
var _seen_msec: int = 0
var _steps: int = 0


func _init(window: Window, rect: Rect2i, maximized: bool) -> void:
	_window = window
	_rect = rect
	_maximized = maximized
	_seen = rect


## Watches `window`, which was just placed at `rect`. The window holds the guard until it is done.
static func watch(window: Window, rect: Rect2i, maximized: bool, platform: String = OS.get_name()) -> void:
	stop(window)
	if platform != "Windows":
		return
	var guard: StartPlaceGuard = StartPlaceGuard.new(window, rect, maximized)
	window.set_meta(META, guard)
	if window.is_inside_tree():
		window.get_tree().process_frame.connect(guard._on_frame)


static func of(window: Window) -> StartPlaceGuard:
	var held: Variant = window.get_meta(META) if window.has_meta(META) else null
	if held is StartPlaceGuard:
		var guard: StartPlaceGuard = held
		return guard
	return null


static func stop(window: Window) -> void:
	var guard: StartPlaceGuard = of(window)
	if guard == null:
		return
	guard.done = true
	if window.is_inside_tree() and window.get_tree().process_frame.is_connected(guard._on_frame):
		window.get_tree().process_frame.disconnect(guard._on_frame)
	window.remove_meta(META)


func _on_frame() -> void:
	tick(Time.get_ticks_msec())
	if done:
		stop(_window)


## One look at the window. Returns true when it was put back.
func tick(now_msec: int) -> bool:
	if done:
		return false
	if _until_msec < 0:
		_until_msec = now_msec + WATCH_MSEC
	var rect: Rect2i = Rect2i(_window.position, _window.size)
	if _window.mode != Window.MODE_WINDOWED:
		# Still as placed, or the player's own maximize or minimize: a zone tool does neither.
		done = not (_maximized and _window.mode == Window.MODE_MAXIMIZED) or now_msec >= _until_msec
		return false
	if rect != _seen:
		_seen = rect
		_seen_msec = now_msec
		_steps += 1
		done = _steps >= DRAG_STEPS
		return false
	if rect == _rect:
		# Never moved, moved back, or a maximized window the player restored.
		done = _maximized or now_msec >= _until_msec
		return false
	if now_msec - _seen_msec < SETTLE_MSEC:
		return false
	done = true
	put(_window, _rect, _maximized)
	print("eawr-mods: window put back to %s: another program moved it to %s while it opened" % [
		WindowTrace.rect_text(_rect.position, _rect.size), WindowTrace.rect_text(rect.position, rect.size)])
	return true


static func put(window: Window, rect: Rect2i, maximized: bool) -> void:
	window.mode = Window.MODE_WINDOWED
	window.size = rect.size
	window.position = rect.position
	if maximized:
		window.mode = Window.MODE_MAXIMIZED

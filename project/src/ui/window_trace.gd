class_name WindowTrace
extends RefCounted
## One godot.log line when the manager window changes size or focus, or was only moved, and the window's rectangle in
## the once-a-minute idle line: what is needed to tell WHO changed the window if it ever takes another window's place
## again (owner 12-09: the launcher opened at the game's rectangle; it could not be reproduced on a rig, so the
## next occurrence has to leave a trace). Reads only; it never changes the window.

## A size change is logged once the size has stayed this long, so that a drag does not write a line per step.
const SETTLE_MSEC: int = 500

var _window: Window
var _game_active: Callable
var _resized_msec: int = -1
var _logged_position: Vector2i


func _init(window: Window, game_active: Callable) -> void:
	_window = window
	_game_active = game_active


## Starts tracing `window`; `game_active` answers whether a game is starting or running. The caller keeps the returned
## trace (the signals alone do not hold it), calls tick() every frame and moved() once a minute.
static func install(window: Window, game_active: Callable) -> WindowTrace:
	var trace: WindowTrace = WindowTrace.new(window, game_active)
	window.size_changed.connect(trace.resized)
	window.focus_entered.connect(trace.note.bind("focus-in"))
	window.focus_exited.connect(trace.note.bind("focus-out"))
	trace.note("start")
	return trace


## The size changed; only tests give `now_msec`.
func resized(now_msec: int = -1) -> void:
	_resized_msec = now_msec if now_msec >= 0 else Time.get_ticks_msec()


## Logs a size change that has settled. Returns the line, or "".
func tick(now_msec: int) -> String:
	if _resized_msec < 0 or now_msec - _resized_msec < SETTLE_MSEC:
		return ""
	_resized_msec = -1
	return note("size")


## Logs a window moved since the last line (a move has no signal). Returns the line, or "".
func moved() -> String:
	if _window.position == _logged_position:
		return ""
	return note("move")


func note(why: String) -> String:
	var active: bool = _game_active.call() == true
	_logged_position = _window.position
	var line: String = describe(why, _window.position, _window.size, _window.mode, _window.has_focus(), active)
	print(line)
	return line


static func describe(why: String, position: Vector2i, size: Vector2i, mode: int, focused: bool, game_active: bool) -> String:
	return "eawr-mods: window %s rect=%s mode=%d focused=%s game=%s" % [why, rect_text(position, size), mode,
		str(focused).to_lower(), str(game_active).to_lower()]


static func rect_text(position: Vector2i, size: Vector2i) -> String:
	return "%d,%d,%dx%d" % [position.x, position.y, size.x, size.y]

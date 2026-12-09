class_name WindowTrace
extends RefCounted
## One godot.log line whenever the manager window changes size or focus, and the window's rectangle in the
## once-a-minute idle line: what is needed to tell WHO changed the window if it ever takes another window's place
## again (owner 12-09: the launcher opened at the game's rectangle; it could not be reproduced on a rig, so the
## next occurrence has to leave a trace). Reads only; it never changes the window.

var _window: Window
var _game_active: Callable


func _init(window: Window, game_active: Callable) -> void:
	_window = window
	_game_active = game_active


## Starts tracing `window`; `game_active` answers whether a game is starting or running. The trace lives as long
## as the window (it is kept as a meta entry, signals alone would not hold it).
static func install(window: Window, game_active: Callable) -> void:
	var trace: WindowTrace = WindowTrace.new(window, game_active)
	window.set_meta("window_trace", trace)
	window.size_changed.connect(trace.note.bind("size"))
	window.focus_entered.connect(trace.note.bind("focus-in"))
	window.focus_exited.connect(trace.note.bind("focus-out"))
	trace.note("start")


func note(why: String) -> void:
	var active: bool = _game_active.call() == true
	print(describe(why, _window.position, _window.size, _window.mode, _window.has_focus(), active))


static func describe(why: String, position: Vector2i, size: Vector2i, mode: int, focused: bool, game_active: bool) -> String:
	return "eawr-mods: window %s rect=%s mode=%d focused=%s game=%s" % [why, rect_text(position, size), mode,
		str(focused).to_lower(), str(game_active).to_lower()]


static func rect_text(position: Vector2i, size: Vector2i) -> String:
	return "%d,%d,%dx%d" % [position.x, position.y, size.x, size.y]

class_name IdleDiagnostics
extends RefCounted
## One launcher.log line per minute that says what the window does while idle (issue 64): loop iterations per
## second, frames drawn per second, the loop sleep in force, the open requests and the focus state. A healthy idle
## window shows about 60 iterations/s (20 when quiet, 4 unattended) and about 0 frames drawn/s.

const INTERVAL_MSEC: int = 60000

var _start_msec: int
var _start_iterations: int
var _start_drawn: int


func _init(now_msec: int, iterations: int, drawn: int) -> void:
	_start_msec = now_msec
	_start_iterations = iterations
	_start_drawn = drawn


func due(now_msec: int) -> bool:
	return now_msec - _start_msec >= INTERVAL_MSEC


## The line for the window since the last sample; starts the next window.
func sample(now_msec: int, iterations: int, drawn: int, state: Dictionary) -> String:
	var seconds: float = maxf(0.001, (now_msec - _start_msec) / 1000.0)
	var line: String = format(seconds, iterations - _start_iterations, drawn - _start_drawn, state)
	_start_msec = now_msec
	_start_iterations = iterations
	_start_drawn = drawn
	return line


## The line's state for the manager `window`, its loop governor and the open requests.
static func state_of(window: Window, idle: IdleGovernor, requests: PackedStringArray) -> Dictionary:
	return {"low_processor": OS.low_processor_usage_mode, "sleep_usec": OS.low_processor_usage_mode_sleep_usec,
		"mode": "unattended" if idle.is_unattended() else "attended", "requests": requests,
		"focused": window.has_focus(), "minimized": window.mode == Window.MODE_MINIMIZED,
		"rect": WindowTrace.rect_text(window.position, window.size)}


## `state`: low_processor (bool), sleep_usec (int), mode (String), requests (PackedStringArray), focused, minimized,
## and the window rectangle as text (rect, optional: the line then ends with window=x,y,WxH).
static func format(seconds: float, iterations: int, drawn: int, state: Dictionary) -> String:
	var requests: PackedStringArray = state.get("requests", PackedStringArray())
	var sleep_usec: int = state.get("sleep_usec", 0)
	return "eawr-mods: idle-stats seconds=%.1f iterations_per_s=%.1f drawn_per_s=%.2f low_processor=%s sleep_ms=%d mode=%s requests=%d [%s] focused=%s minimized=%s" % [
		seconds, iterations / seconds, drawn / seconds, str(state.get("low_processor", false)).to_lower(),
		sleep_usec / 1000, str(state.get("mode", "")), requests.size(), ",".join(requests),
		str(state.get("focused", false)).to_lower(), str(state.get("minimized", false)).to_lower()] + (" window=" + str(state["rect"]) if state.has("rect") else "")

class_name IdleGovernor
extends RefCounted
## Keeps the manager window quiet while a game runs and nobody is looking at it.
##
## EAWR keeps this launcher open next to the game (stay-open launch). Without a governor the window redraws and
## polls at full frame rate for the whole session. While a game is active and the window is not focused (or is
## minimized) the governor puts the main loop in low-processor mode with a long sleep: nothing is redrawn until
## something changes, the per-second file polls still run, and the window wakes on focus or when the game exits.
## It never touches the service connection or any request, only how often this process wakes up.

enum Mode { ATTENDED, UNATTENDED }

## Loop sleep (microseconds) in low-processor mode while someone is using the window: about one 60 Hz frame.
const ATTENDED_SLEEP_USEC: int = 16000
## Loop sleep while a game runs and the window is unfocused or minimized: four wakeups per second.
const UNATTENDED_SLEEP_USEC: int = 250000

var mode: Mode = Mode.ATTENDED
## False until apply() ran once; the first apply always writes the engine settings.
var _applied: bool = false


## UNATTENDED only while a game is active and the window has no focus or is minimized.
static func choose(window_focused: bool, window_minimized: bool, game_active: bool) -> Mode:
	if game_active and (window_minimized or not window_focused):
		return Mode.UNATTENDED
	return Mode.ATTENDED


static func sleep_usec(for_mode: Mode) -> int:
	return UNATTENDED_SLEEP_USEC if for_mode == Mode.UNATTENDED else ATTENDED_SLEEP_USEC


## Switches the engine settings when the mode changes (or on the first call). Returns true when it switched.
func apply(next_mode: Mode) -> bool:
	if _applied and next_mode == mode:
		return false
	_applied = true
	mode = next_mode
	OS.low_processor_usage_mode = true
	OS.low_processor_usage_mode_sleep_usec = sleep_usec(next_mode)
	return true


func is_unattended() -> bool:
	return mode == Mode.UNATTENDED

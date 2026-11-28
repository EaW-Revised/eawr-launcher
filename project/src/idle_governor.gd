class_name IdleGovernor
extends RefCounted
## Keeps the manager window quiet while nobody is looking at it (and while it sits idle).
##
## EAWR keeps this launcher open next to the game (stay-open launch). Without a governor the window redraws and
## polls at full frame rate for the whole session. While the window is not focused or is minimized (a game
## running or not: nobody is using it) the governor puts the main loop in low-processor mode with a long sleep: nothing is redrawn until
## something changes and the per-second file polls still run. Focus, or the game exiting, returns the normal rate.
## While a request to the mods service is open the loop keeps the normal rate, so answers (and the next request
## of a chain) are read within one frame and a large paged answer cannot stall on a full pipe. Requests without a
## deadline (`records.index`, `loadcheck.start`, timeout -1) stay open until answered or cancelled, and the unattended
## saving does not hold meanwhile: the window then costs what an attended idle one does (about 1.6% of a core against
## 0.6%). Measured on the preview-j1 kit: `records.index` was open 15 s, `loadcheck.start` for over 120 s.
## It never touches the service connection or any request, only how often this process wakes up.
##
## A focused window never sleeps longer than QUIET_SLEEP_USEC (50 ms): the first click after a long pause waits for the
## running sleep, and measured focused cost at 50 ms was about 1.0% of a core against 0.85% at 250 ms (issue 8659), so
## the long sleep is kept for unfocused and minimized windows only.
##
## "Game active" is file based: this window's pending launch, or the state file / instances EAWR published. A
## state file left by a crashed game keeps an unfocused window slow until it is focused or the state is cleared.

enum Mode { ATTENDED, UNATTENDED }

## Loop sleep (microseconds) in low-processor mode while someone is using the window: about one 60 Hz frame.
const ATTENDED_SLEEP_USEC: int = 16000
## Loop sleep while attended but quiet (no input for QUIET_AFTER_MSEC and no request open): 20 wakeups per second.
const QUIET_SLEEP_USEC: int = 50000
## Milliseconds without input before an attended window counts as quiet.
const QUIET_AFTER_MSEC: int = 10000
## Loop sleep while a game runs, the window is unfocused or minimized, and no request is open: 4 wakeups per second.
const UNATTENDED_SLEEP_USEC: int = 250000

var mode: Mode = Mode.ATTENDED
var _requests_open: bool = false
## True while attended and no input arrived for QUIET_AFTER_MSEC; any input clears it at once.
var _quiet: bool = false
var _game_active: bool = false
var _last_input_msec: int = 0
## False until update() ran once; the first update always writes the engine settings.
var _applied: bool = false
## When the previous loop ended (microseconds); 0 before the first loop.
var _last_loop_usec: int = 0


## UNATTENDED while the window has no focus or is minimized. `game_active` only matters to the Workshop poll.
static func choose(window_focused: bool, window_minimized: bool, _game_active_now: bool = false) -> Mode:
	if window_minimized or not window_focused:
		return Mode.UNATTENDED
	return Mode.ATTENDED


static func sleep_usec(for_mode: Mode, requests_open: bool = false, quiet: bool = false) -> int:
	if requests_open:
		return ATTENDED_SLEEP_USEC
	if for_mode == Mode.UNATTENDED:
		return UNATTENDED_SLEEP_USEC
	return QUIET_SLEEP_USEC if quiet else ATTENDED_SLEEP_USEC


## Re-chooses the mode and writes the engine settings. Returns true when the mode changed (or on the first call).
func update(window_focused: bool, window_minimized: bool, game_active: bool, requests_open: bool) -> bool:
	var next_mode: Mode = choose(window_focused, window_minimized, game_active)
	var changed: bool = not _applied or next_mode != mode
	_applied = true
	mode = next_mode
	_game_active = game_active
	_requests_open = requests_open
	_write()
	return changed


## Called at the end of every frame: a request opened or answered changes the sleep, not the mode.
func note_requests(requests_open: bool) -> void:
	if _applied and requests_open != _requests_open:
		_requests_open = requests_open
		_write()


## The loop sleep in force now.
func current_sleep_usec() -> int:
	return sleep_usec(mode, _requests_open, _quiet)


## Any input (key, mouse, touch) ends the quiet state: the normal attended sleep is back before the next frame.
func note_input(now_msec: int) -> void:
	_last_input_msec = now_msec
	if _quiet:
		_quiet = false
		if _applied:
			_write()


## Called every frame: after QUIET_AFTER_MSEC without input an attended window sleeps longer between loops.
func note_time(now_msec: int) -> void:
	var quiet: bool = now_msec - _last_input_msec >= QUIET_AFTER_MSEC
	if quiet != _quiet:
		_quiet = quiet
		if _applied:
			_write()


## Microseconds this loop still has to wait so loops stay `current_sleep_usec()` apart. The engine's own sleep ends
## early whenever the window system posts a message, and some machines post them without pause (issue 8860: one
## owner PC ran 35000 loops/s with a 250 ms sleep set); this wait does not depend on the engine.
func wait_usec(now_usec: int) -> int:
	if _last_loop_usec == 0:
		return 0
	return clampi(_last_loop_usec + current_sleep_usec() - now_usec, 0, current_sleep_usec())


## Records the end of a loop (after any wait).
func loop_done(now_usec: int) -> void:
	_last_loop_usec = now_usec


func is_unattended() -> bool:
	return mode == Mode.UNATTENDED


## The Workshop change poll runs only while the window is visible or focused and a game is not running unattended.
func workshop_watching(window_visible: bool, window_focused: bool) -> bool:
	return (window_visible or window_focused) and not (is_unattended() and _game_active)


func _write() -> void:
	OS.low_processor_usage_mode = true
	OS.low_processor_usage_mode_sleep_usec = current_sleep_usec()

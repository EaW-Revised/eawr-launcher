class_name PlayRoom
extends RefCounted
## Gets the manager window out of the game's way at Play (#8382; the rules are MainWindowGeometry.make_room): it
## minimizes when it sits on the monitor the game will use (always with one monitor) and comes back in place by
## itself when the game(s) it minimized for have exited; on another monitor it stays. It never moves to another
## monitor. Only Play's own minimize counts; a player's minimize never does.
##
## A game is "primary" (this manager's instance 1 through the launch loop) or a PID: a directly started game, or the
## native launcher started for an extra instance, which lives as long as that instance's game.

## How long Play for an extra instance waits for its slot claim before treating its game as a first run.
const EXTRA_WAIT_MSEC: int = 5000

var _games: Array = []
var _maximized: bool = false
var _instances: InstanceState = null
var _extra_pid: int = 0
var _extra_deadline_msec: int = 0


## Play started this manager's own game, which keeps its window place in the game's own user-data folder.
func for_game(game: Variant) -> void:
	_make_room(GameWindowPlace.monitor(), game)


## Play started an extra instance through its native launcher `pid`. That game runs with its own APPDATA
## (instances/<n>/appdata), so its window place is read there once the launcher has claimed slot n (it claims before
## it starts the game). Without a file there yet, or with no claim in time, the game opens like a first run: on the
## primary monitor.
func for_instance(instances: InstanceState, pid: int) -> void:
	_instances = instances
	_extra_pid = pid
	_extra_deadline_msec = Time.get_ticks_msec() + EXTRA_WAIT_MSEC
	_resolve_instance()


## Each launcher poll; `running` (game -> bool) says whether a game still runs.
func poll(running: Callable) -> void:
	if _extra_pid > 0:
		_resolve_instance()
	if restore_due(running):
		var window: Window = _window()
		if window != null and window.mode == Window.MODE_MINIMIZED:
			window.mode = restore_mode()


## Play minimized the manager for `game`; `maximized` is how the window was before.
func minimized_for(game: Variant, maximized: bool) -> void:
	if not _games.has(game):
		_games.append(game)
	_maximized = maximized


func waiting() -> bool:
	return not _games.is_empty()


## Drops the games `running` no longer reports; true once, when the last of them has just exited.
func restore_due(running: Callable) -> bool:
	if _games.is_empty():
		return false
	_games = _games.filter(running)
	return _games.is_empty()


## The mode to restore the minimized manager to: the one it had before Play minimized it.
func restore_mode() -> Window.Mode:
	return Window.MODE_MAXIMIZED if _maximized else Window.MODE_WINDOWED


func _resolve_instance() -> void:
	var id: int = _instances.claimed_id(_extra_pid)
	if id == 0:
		if not OS.is_process_running(_extra_pid):
			_extra_pid = 0  # it exited without claiming a slot: no game to make room for
			return
		if Time.get_ticks_msec() < _extra_deadline_msec:
			return
	_make_room(GameWindowPlace.monitor(_instances.game_folder(id)) if id > 0 else Rect2i(), _extra_pid)
	_extra_pid = 0


func _make_room(game_monitor: Rect2i, game: Variant) -> void:
	var window: Window = _window()
	if window == null:
		return
	var maximized: bool = window.mode == Window.MODE_MAXIMIZED
	if MainWindowGeometry.make_room(window, game_monitor) == "minimize":
		minimized_for(game, maximized)


## The manager's window: the scene tree's root.
static func _window() -> Window:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	return tree.root if tree != null else null

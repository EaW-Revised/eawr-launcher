extends Node
## The first-run card and the first profile against the REAL mods service (real EAWR.exe --mods, real window): the card,
## New profile…, the name step, the empty-name message, the created profile selected, and the built-in Unmodded FoC.
## An autoload of a STAGED launcher folder only (the staging script appends [autoload] CaptureFirstRunReal=...). It does
## nothing unless EAWR_CAPTURE_SANDBOX=1 and EAWR_CAPTURE_REAL_OUT=<dir> are set (isolated APPDATA / --user-data).
## Last it presses PLAY on Unmodded FoC: once the game runs it writes <dir>/game-ready.txt, waits for the staging script's
## screen grab (<dir>/game-shot.txt; the script then ends the game by its pid) and takes one more launcher picture.
## It ends by writing <dir>/capture-done.txt and quitting the launcher.

const TIMEOUT_SECONDS: float = 90.0

var _out: String = ""
var _log: FileAccess = null
var _manager: ManagerScreen = null
var _model: ManagerModel = null


func _ready() -> void:
	if OS.get_environment("EAWR_CAPTURE_SANDBOX") != "1" or OS.get_environment("EAWR_CAPTURE_REAL_OUT").is_empty():
		queue_free()
		return
	_out = OS.get_environment("EAWR_CAPTURE_REAL_OUT")
	DirAccess.make_dir_recursive_absolute(_out)
	_log = FileAccess.open(_out.path_join("driver.log"), FileAccess.WRITE)
	_run.call_deferred()


func _note(text: String) -> void:
	var line: String = "%s %s" % [Time.get_time_string_from_system(), text]
	print("CAPTURE-REAL ", line)
	if _log != null:
		_log.store_line(line)
		_log.flush()


func _run() -> void:
	await _frames(10)
	var main: Control = get_tree().current_scene as Control
	_manager = main.get_node("%Manager") as ManagerScreen
	_model = _manager.model
	get_tree().root.size = Vector2i(1200, 800)
	await _wait_until(func() -> bool: return _model.discovery_complete and not _model.busy and _model.loaded, "discovery", 60.0)
	_note("first_run=%s profiles=%d records=%d game=%s banner='%s'" % [str(_model.first_run), _model.profiles.size(), _model.records.size(), _model.game_root(), _model.banner])
	var names_note: AcceptDialog = _manager.get_node("%SteamNamesNote") as AcceptDialog
	if names_note.visible:
		names_note.get_ok_button().pressed.emit()
		await _frames(20)
	await _save("real-01-firstrun-card")
	(_manager.get_node("%NewProfile") as Button).pressed.emit()
	await _frames(10)
	await _save("real-02-name-step")
	var field: LineEdit = _manager.get_node("%FirstName") as LineEdit
	field.text = ""
	field.text_changed.emit("")
	(_manager.get_node("%Create") as Button).pressed.emit()
	await _frames(10)
	await _save("real-03-empty-name-message")
	field.text = "My first profile"
	field.text_changed.emit(field.text)
	(_manager.get_node("%Create") as Button).pressed.emit()
	await _wait_until(func() -> bool: return not _model.first_run and not _model.selected.is_empty() and not _model.busy, "first profile created and selected")
	await _frames(30)
	_note("selected=%s profiles=%s banner='%s'" % [str(_model.selected.get("name")), str(_model.profiles.map(func(p: Dictionary) -> String: return str(p.get("name")))), _model.banner])
	await _save("real-04-main-after-first-profile")
	var picker: OptionButton = _manager.get_node("%ProfilePicker") as OptionButton
	picker.show_popup()
	await _frames(10)
	await _save("real-05-picker-lists-unmodded")
	picker.get_popup().hide()
	await _frames(6)
	_model.select_profile(ManagerState.BUILTIN_ID)
	await _wait_until(func() -> bool: return _model.selected_is_builtin() and not _model.busy, "built-in selected (saved on first use)")
	await _frames(30)
	_note("builtin selected=%s launchable=%s can_play=%s banner='%s'" % [str(_model.selected_is_builtin()), str(_model.selected_launchable), str(_model.can_play()), _model.banner])
	await _save("real-06-unmodded-selected-play-enabled")
	await _play_unmodded()
	var done: FileAccess = FileAccess.open(_out.path_join("capture-done.txt"), FileAccess.WRITE)
	if done != null:
		done.store_string("done")
		done.close()
	_note("quit")
	if _log != null:
		_log.close()
	get_tree().quit(0)


## PLAY through the real button signal: the real game process starts from the launcher with no mod layers.
func _play_unmodded() -> void:
	var play: Button = _manager.get_node("%Play") as Button
	_note("play disabled=%s text='%s'" % [str(play.disabled), play.text])
	play.pressed.emit()
	var started: bool = await _wait_until(func() -> bool: return _model.instances != null and not _model.instances.rows.is_empty(), "game started", 60.0)
	if not started:
		_note("banner='%s'" % _model.banner)
		await _save("real-07-play-failed")
		return
	var pid: int = int(float(str(_model.instances.rows[0].get("pid", "0"))))
	_note("game pid %d" % pid)
	await _wait_seconds(45.0) # the game's own start-up to its main menu
	var ready: FileAccess = FileAccess.open(_out.path_join("game-ready.txt"), FileAccess.WRITE)
	if ready != null:
		ready.store_string(str(pid))
		ready.close()
	await _wait_until(func() -> bool: return FileAccess.file_exists(_out.path_join("game-shot.txt")), "screen grab of the game", 60.0)
	await _wait_until(func() -> bool: return _model.instances == null or _model.instances.rows.is_empty(), "game gone (the staging script ends it)", 60.0)
	await _frames(30)
	await _save("real-08-after-game-quit")


func _wait_seconds(seconds: float) -> void:
	var start: int = Time.get_ticks_msec()
	while float(Time.get_ticks_msec() - start) < seconds * 1000.0:
		await get_tree().process_frame


func _frames(count: int = 6) -> void:
	for frame: int in count:
		await get_tree().process_frame


func _wait_until(condition: Callable, label: String, seconds: float = TIMEOUT_SECONDS) -> bool:
	var start: int = Time.get_ticks_msec()
	while float(Time.get_ticks_msec() - start) < seconds * 1000.0:
		if condition.call():
			_note("ok: %s after %d ms" % [label, Time.get_ticks_msec() - start])
			return true
		await get_tree().process_frame
	_note("TIMEOUT: %s" % label)
	return false


func _save(name: String) -> void:
	await _frames(6)
	for node: Node in get_tree().root.find_children("*", "AcceptDialog", true, false):
		(node as Window).hide() # the updater may raise its own prompt on a real start: keep it out of the pictures
	await _frames(3)
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	_note("png %s %s" % [name, str(error)])

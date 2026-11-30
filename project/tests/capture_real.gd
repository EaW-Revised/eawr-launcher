extends Node
## Pictures of the launcher running against the REAL mods service (the parts a synthetic capture cannot show): the
## Running strip while a game runs, the unsaved-order line, the Records tab, the zip unpack progress + Cancel line and
## the real tooltips. It drives the real window with injected mouse events and saves what the window drew.
##
## It is an autoload of a STAGED launcher folder, never of the committed project: tools staging appends
##   [autoload]  CaptureReal="*res://tests/capture_real.gd"
## to that copy's project.godot, so the shipped launcher never loads it. It does nothing unless BOTH are set:
##   EAWR_CAPTURE_SANDBOX=1       the same guard as capture_menus: it writes profiles and a Mods folder, so run it
##                                only with an isolated APPDATA / --user-data
##   EAWR_CAPTURE_REAL_OUT=<dir>  where the PNGs and driver.log go
## Optional: EAWR_CAPTURE_REAL_ZIP=<big .zip> (a mod zip large enough to still be unpacking a moment later).
## It ends by writing <dir>/capture-done.txt and quitting the launcher.

const TIMEOUT_SECONDS: float = 120.0

var _out: String = ""
var _log: FileAccess = null
var _main: Control = null
var _manager: ManagerScreen = null
var _model: ManagerModel = null
var _mod_keys: Array[String] = []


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
	_main = get_tree().current_scene as Control
	_manager = _main.get_node("%Manager") as ManagerScreen
	_model = _manager.model
	get_tree().root.size = Vector2i(1200, 800)
	_note("window %s service %s" % [str(get_tree().root.size), str(_model.client.state)])
	for step: Callable in [_step_first_run, _step_profile, _step_unsaved, _step_menus, _step_records, _step_zip, _step_running]:
		await step.call()
	_note("steps done")
	_finish()


func _finish() -> void:
	var done: FileAccess = FileAccess.open(_out.path_join("capture-done.txt"), FileAccess.WRITE)
	if done != null:
		done.store_string("done")
		done.close()
	_note("quit")
	if _log != null:
		_log.close()
	get_tree().quit(0)


# --- steps -----------------------------------------------------------------------------------------------------------

## No profile yet: the first-run card with the real discovery, and the Play tooltip for "no profile".
func _step_first_run() -> void:
	await _wait_until(func() -> bool: return _model.discovery_complete and not _model.busy and _model.loaded, "discovery", 45.0)
	_note("first_run=%s records=%d game=%s banner='%s'" % [str(_model.first_run), _model.records.size(), _model.game_root(), _model.banner])
	await _save("00-first-start-real")
	var names_note: AcceptDialog = _manager.get_node("%SteamNamesNote") as AcceptDialog
	if names_note.visible:
		names_note.get_ok_button().pressed.emit()
		await _frames(20)
	await _save("01-first-run-card-real")
	await _hover(_manager.get_node("%Play") as Control, 1.3)
	await _save("02-play-disabled-no-profile-tooltip")
	await _hover(null, 0.2)


## Creates the profile from the Mods-folder mods the staging script placed, through the model like the card does.
func _step_profile() -> void:
	var layers: Array[Dictionary] = []
	for record: Dictionary in _model.records:
		if str(record.get("kind", "")) == "mods-folder" or str(record.get("key", "")).begins_with("mods:"):
			layers.append({"key": str(record["key"]), "root": str(record.get("root", ""))})
			_mod_keys.append(str(record["key"]))
	_note("layers for the profile: %s" % str(_mod_keys))
	_model.create_from_picks("Real run profile", layers)
	await _wait_until(func() -> bool: return not _model.selected.is_empty() and not _model.busy, "profile created")
	await _frames(30)
	await _save("03-main-with-profile-real")


## Ticks a mod with a real click on its check box: the "Unsaved load order" line, Save/Revert, Play greyed with its reason.
func _step_unsaved() -> void:
	var tree: Tree = _manager.get_node("%Layers") as Tree
	var target: TreeItem = null
	var row: TreeItem = tree.get_root()
	var queue: Array[TreeItem] = [row]
	while not queue.is_empty() and target == null:
		var item: TreeItem = queue.pop_front()
		if item != null and item.get_cell_mode(1) == TreeItem.CELL_MODE_CHECK and item.is_editable(1):
			target = item
		var child: TreeItem = item.get_first_child() if item != null else null
		while child != null:
			queue.append(child)
			child = child.get_next()
	if target == null:
		_note("NO checkable row in the list")
		return
	target.select(0)
	await _frames(4)
	var area: Rect2 = tree.get_item_area_rect(target, 1)
	await _click(tree.get_global_rect().position + area.position + area.size / 2.0)
	await _frames(20)
	var editor: LoadOrderEditor = _manager.get_node("%LoadOrder") as LoadOrderEditor
	_note("after click dirty=%s" % str(editor.dirty))
	await _save("04-unsaved-order-line-real")
	await _hover(_manager.get_node("%Play") as Control, 1.3)
	await _save("05-play-disabled-unsaved-tooltip")
	await _hover(null, 0.2)
	(_manager.get_node("%RevertOrder") as Button).pressed.emit()
	await _frames(20)
	await _save("06-reverted-real")


## Every menu entry that carries a tooltip, hovered for real.
func _step_menus() -> void:
	var index: int = 0
	for menu_name: String in ["ProfileMenu", "WorkshopMenu"]:
		var button: MenuButton = _manager.get_node("TopBar/" + menu_name) as MenuButton
		var popup: PopupMenu = button.get_popup()
		popup.popup(Rect2i(Vector2i(button.get_global_rect().position + Vector2(0, button.size.y + 2)), Vector2i(0, 0)))
		await _frames(8)
		await _save("07-menu-%s-open-real" % menu_name.to_snake_case())
		for item: int in popup.item_count:
			if popup.is_item_separator(item):
				continue
			_note("menu %s item %d '%s' disabled=%s tooltip='%s'" % [menu_name, item, popup.get_item_text(item),
				str(popup.is_item_disabled(item)), popup.get_item_tooltip(item)])
			var point: Vector2 = await _find_item(popup, item)
			if point.x < 0.0:
				_note("could not place the pointer on %s item %d" % [menu_name, item])
				continue
			_popup_motion(popup, point + Vector2(-2, 0))
			await _frames(2)
			_popup_motion(popup, point)
			await get_tree().create_timer(1.3).timeout
			index += 1
			var tip: String = popup.get_item_tooltip(item)
			if not tip.is_empty() or popup.is_item_disabled(item):
				await _save("08-%s-item-%d-tooltip-real" % [menu_name.to_snake_case(), item])
		popup.hide()
		await _frames(6)
	await _hover(null, 0.2)


func _step_records() -> void:
	var view: RecordsView = _manager.get_node("%Records") as RecordsView
	var tabs: TabContainer = view.get_parent() as TabContainer
	_note("records tab hidden=%s capability=%s" % [str(tabs.is_tab_hidden(view.get_index())),
		str(_model.client.has_capability("records.index"))])
	tabs.current_tab = view.get_index()
	await _wait_until(func() -> bool: return not view.records.pending and not view.records.rows.is_empty(), "records")
	await _frames(20)
	await _save("09-records-tab-real")


## A big zip: mid-way picture (progress + Cancel), the result line with its short path, its tooltip, the clash prompt.
func _step_zip() -> void:
	var zip_path: String = OS.get_environment("EAWR_CAPTURE_REAL_ZIP")
	if zip_path.is_empty() or not FileAccess.file_exists(zip_path):
		_note("no big zip given: zip steps skipped")
		return
	var controller: ZipImportController = _manager.get_node("ZipImport") as ZipImportController
	var tabs: TabContainer = _manager.get_node("%Details") as TabContainer
	tabs.current_tab = 0
	controller.open_zip(zip_path)
	var half: bool = await _wait_until(func() -> bool: return _zip_fraction(controller) >= 0.25, "zip a quarter done", 60.0)
	_note("zip progress visible=%s" % str(controller.progress_line.visible))
	await _save("10-zip-unpack-progress-cancel-real")
	if not half:
		return
	await _hover(controller.cancel_button, 1.3)
	await _save("11-zip-cancel-button-hover-real")
	await _hover(null, 0.2)
	await _wait_until(func() -> bool: return not controller.is_running(), "zip finished", 180.0)
	await _frames(20)
	await _save("12-zip-result-line-real")
	await _hover(controller.result_label, 1.4)
	await _save("13-zip-result-short-path-tooltip-real")
	await _hover(null, 0.2)
	controller.open_zip(zip_path)
	await _frames(30)
	await _save("14-zip-clash-dialog-real")
	controller.clash_dialog.hide()
	await _frames(10)


## Play for real, then the Running strip while the game runs. A hung game window cannot be made on demand (suspending the
## game process did not make the native supervisor raise its prompt), so the Force close state is drawn by writing the
## supervisor's own status file with the prompt flag set; the picture is labelled as forced in the index.
func _step_running() -> void:
	var play: Button = _manager.get_node("%Play") as Button
	_note("play disabled=%s" % str(play.disabled))
	await _save("15-before-play-real")
	play.pressed.emit()
	var panel: RunningPanel = _manager.get_node("RunningPanel") as RunningPanel
	var running: bool = await _wait_until(func() -> bool:
		return _model.instances != null and not _model.instances.rows.is_empty() and not panel.summary.text.begins_with("No games"), "game running", 150.0)
	await _frames(40)
	await _save("16-running-strip-real")
	_note("running=%s summary='%s' force_visible=%s" % [str(running), panel.summary.text, str(panel.force_button.visible)])
	await get_tree().create_timer(25.0).timeout
	OS.execute("powershell.exe", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", OS.get_environment("EAWR_CAPTURE_REAL_SHOT"),
		_out.path_join("desktop-game-running.png")], [], true)
	await _save("17-running-strip-game-window-open-real")
	var options: Dictionary = LauncherArguments.from_command_line()
	var watchdog_path: String = str(options.get("--eawr-watchdog", ""))
	_note("watchdog now: %s" % FileAccess.get_file_as_string(watchdog_path))
	var forced: bool = await _force_prompt(watchdog_path, panel)
	await _save("18-force-close-strip-forced-prompt")
	if forced:
		await _hover(panel.force_button, 1.3)
		await _save("19-force-close-tooltip-forced-prompt")
		await _hover(null, 0.2)
	_note("force close visible=%s" % str(panel.force_button.visible))
	# Done before the last click: Force close ends this whole session (game, manager, service), as designed.
	var done: FileAccess = FileAccess.open(_out.path_join("capture-done.txt"), FileAccess.WRITE)
	done.store_string("done")
	done.close()
	if forced and panel.force_button.visible:
		panel.force_button.pressed.emit()
		await get_tree().create_timer(2.0).timeout
		await _save("20-force-close-closing-real")
		await get_tree().create_timer(8.0).timeout
	_note("running step done")


## Keeps the supervisor's status file saying "prompt" for a few seconds, which the manager polls once a second.
func _force_prompt(path: String, panel: RunningPanel) -> bool:
	var status: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not status is Dictionary:
		_note("watchdog file unreadable: cannot force the prompt")
		return false
	var data: Dictionary = status
	data["hung"] = true
	data["prompt"] = true
	data["hung_ms"] = 20000
	_note("watchdog token option '%s' file token '%s'" % [str(LauncherArguments.from_command_line().get("--eawr-watchdog-token", "")), str(data.get("token", ""))])
	for step: int in 40:
		var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(data))
			file.close()
		else:
			_note("could not open the watchdog file: %s" % str(FileAccess.get_open_error()))
		await get_tree().create_timer(0.1).timeout
		if step % 10 == 9:
			_note("step %d hung=%s visible=%s file=%s" % [step, str(panel.watchdog.hung), str(panel.force_button.visible), FileAccess.get_file_as_string(path)])
		if panel.force_button.visible and step > 15:
			return true
	return panel.force_button.visible


# --- helpers ---

## How much of the zip the unpack thread has written, 0..1 (0 until the job exists and knows its total).
func _zip_fraction(controller: ZipImportController) -> float:
	if controller._job == null:
		return 0.0
	var progress: Dictionary = controller._job.progress()
	var total: int = int(str(progress["total"]))
	return float(int(str(progress["done"]))) / float(total) if total > 0 else 0.0

func _suspend(pid: int, hold: bool) -> void:
	var call: String = "NtSuspendProcess" if hold else "NtResumeProcess"
	var script_path: String = _out.path_join("suspend.ps1")
	var script: FileAccess = FileAccess.open(script_path, FileAccess.WRITE)
	script.store_string("Add-Type -Name N -Namespace W -MemberDefinition '[DllImport(\"ntdll.dll\")] public static extern int %s(IntPtr h);'
" % call
		+ "$p = Get-Process -Id %d
[W.N]::%s($p.Handle)
" % [pid, call])
	script.close()
	var output: Array = []
	OS.execute("powershell.exe", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script_path], output, true)
	_note("suspend=%s -> %s" % [str(hold), str(output)])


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
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	_note("png %s %s" % [name, str(error)])


func _motion(point: Vector2) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	Input.parse_input_event(event)


## Pointer over `control` (or away from everything for null) for `seconds`: long enough for the real tooltip to show.
func _hover(control: Control, seconds: float) -> void:
	await _hover_at(control.get_global_rect().get_center() if control != null else Vector2(1190, 790), seconds)


func _hover_at(point: Vector2, seconds: float) -> void:
	_motion(point + Vector2(-3, 0))
	await _frames(2)
	_motion(point)
	var start: int = Time.get_ticks_msec()
	while float(Time.get_ticks_msec() - start) < seconds * 1000.0:
		await get_tree().process_frame


func _click(point: Vector2) -> void:
	_motion(point)
	await _frames(3)
	for pressed: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		Input.parse_input_event(event)
		await _frames(3)


## Moves the pointer down the popup (events go to the popup's own window) until it reports `item` hovered; returns the
## local point, or (-1, -1).
func _find_item(popup: PopupMenu, item: int) -> Vector2:
	var x: float = float(popup.size.x) / 2.0
	var y: float = 10.0
	var seen: Array[int] = []
	while y < float(popup.size.y) - 8.0:
		_popup_motion(popup, Vector2(x, y))
		await _frames(2)
		if popup.get_focused_item() == item:
			return Vector2(x, y)
		if seen.size() < 40:
			seen.append(popup.get_focused_item())
		y += 4.0
	_note("probe: popup size %s pos %s embedded=%s focused while scanning %s" % [str(popup.size), str(popup.position), str(popup.is_embedded()), str(seen)])
	return Vector2(-1.0, -1.0)


func _popup_motion(popup: PopupMenu, local: Vector2) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.position = local
	event.global_position = local
	popup.push_input(event, true)

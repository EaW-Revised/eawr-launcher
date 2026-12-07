extends Node
## Walkthrough of the Preview channel taking a newer STABLE release in the REAL launcher window (owner rule 12-07):
## the player is on the Preview channel running a pre-release, the feed (the local fake release server) lists the
## stable release that is newer, the player presses the real strip buttons, and the channel setting must still be
## "preview" afterwards. It drives the real window with injected mouse events and saves what the window drew.
##
## It is an autoload of a STAGED launcher folder, never of the committed project: the staging appends
##   [autoload]  CaptureChannelWalk="*res://tests/capture_channel_walk.gd"
## to that copy's project.godot. It does nothing unless all of these are set (an isolated APPDATA is required, the
## walk writes settings and an install folder):
##   EAWR_CAPTURE_SANDBOX=1
##   EAWR_CAPTURE_CHANNEL_OUT=<dir>          the PNGs, driver.log and result.json go here
##   EAWR_CAPTURE_CHANNEL_PORT_FILE=<file>   the fake release server's first line "PORT <n>" (tools/fake_release_server.py)
## It ends by writing <dir>/capture-done.txt and quitting the launcher.

const TIMEOUT_SECONDS: float = 60.0
const INSTALLED: String = "0.3.2-preview.1"

var _out: String = ""
var _log: FileAccess = null
var _result: Dictionary = {}


func _ready() -> void:
	if OS.get_environment("EAWR_CAPTURE_SANDBOX") != "1" or OS.get_environment("EAWR_CAPTURE_CHANNEL_OUT").is_empty():
		queue_free()
		return
	_out = OS.get_environment("EAWR_CAPTURE_CHANNEL_OUT")
	DirAccess.make_dir_recursive_absolute(_out)
	_log = FileAccess.open(_out.path_join("driver.log"), FileAccess.WRITE)
	_run.call_deferred()


func _note(text: String) -> void:
	var line: String = "%s %s" % [Time.get_time_string_from_system(), text]
	print("CAPTURE-CHANNEL ", line)
	if _log != null:
		_log.store_line(line)
		_log.flush()


func _run() -> void:
	await _frames(20)
	var main: Control = get_tree().current_scene as Control
	get_tree().root.size = Vector2i(1200, 800)
	var panel_value: Variant = main.get("_updates")
	var strip_value: Node = main.find_child("UpdateStrip", true, false)
	if not panel_value is UpdatesPanel or not strip_value is UpdateStrip:
		_note("NO updates panel or strip")
		_finish(1)
		return
	var panel: UpdatesPanel = panel_value
	var strip: UpdateStrip = strip_value
	var port: String = await _read_port()
	if port.is_empty():
		_finish(1)
		return
	var client: UpdateClient = panel.client
	# The launcher's own startup check may still be running against the real list: let it end, then forget its result.
	await _wait_until(func() -> bool: return not panel._busy, "startup check over", 20.0)
	client.candidate = {}
	client.manifest = {}
	client.settings.set_available_version("")
	client.settings.record_check(0, "")
	# The real launcher reads the GitHub list; the walk points the same client at the local fake of that list.
	client.listing_url = "http://127.0.0.1:%s/repos/EaW-Revised/EaW-Revised/releases?per_page=30" % port
	client.download.allow_loopback = true
	client.installed_version = INSTALLED
	client.settings.set_enabled(true)
	client.settings.set_channel("preview")
	# The restart would start the installed version; the walk stops at the request for it.
	for connection: Dictionary in panel.restart_requested.get_connections():
		var handler: Callable = connection["callable"]
		panel.restart_requested.disconnect(handler)
	panel.restart_requested.connect(func(version: String) -> void: _result["restart_requested"] = version)
	panel.state_changed.emit()
	await _frames(10)
	_result["installed"] = INSTALLED
	_result["channel_before"] = client.settings.channel()
	await _save("00-preview-channel-on-prerelease")
	var update_value: Node = strip.find_child("UpdateButton", true, false)
	if not update_value is Button:
		_note("NO Update now button")
		_finish(1)
		return
	var update_button: Button = update_value
	# With automatic checks on the strip has no Check now button: this is the startup check.
	panel.check_now()
	await _wait_until(func() -> bool: return update_button.visible and not panel._busy, "stable update offered")
	_result["strip_text"] = strip._label.get_parsed_text()
	_result["offered"] = str(client.manifest.get("version", ""))
	_result["offered_channel"] = str(client.manifest.get("channel", ""))
	await _save("01-stable-update-offered-on-preview")
	await _click_button(update_button)
	await _wait_until(func() -> bool: return _result.has("restart_requested"), "download and install finished")
	await _frames(10)
	_result["channel_after"] = client.settings.channel()
	_result["highest"] = client.store.read_state().get("highest", {})
	_result["installed_versions"] = Array(client.store.installed_versions())
	_result["current"] = client.store.resolve()
	_result["status"] = panel._status.text
	await _save("02-stable-installed-channel-still-preview")
	_finish(0)


func _read_port() -> String:
	var path: String = OS.get_environment("EAWR_CAPTURE_CHANNEL_PORT_FILE")
	var start: int = Time.get_ticks_msec()
	while float(Time.get_ticks_msec() - start) < 30000.0:
		var text: String = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
		var line: String = text.strip_edges().get_slice("\n", 0).strip_edges()
		if line.begins_with("PORT ") and line.length() > 5:
			return line.trim_prefix("PORT ")
		await get_tree().create_timer(0.3).timeout
	_note("TIMEOUT: no PORT line")
	return ""


func _finish(code: int) -> void:
	var result_file: FileAccess = FileAccess.open(_out.path_join("result.json"), FileAccess.WRITE)
	if result_file != null:
		result_file.store_string(JSON.stringify(_result, "  "))
		result_file.close()
	var done: FileAccess = FileAccess.open(_out.path_join("capture-done.txt"), FileAccess.WRITE)
	if done != null:
		done.store_string("done")
		done.close()
	_note("result " + JSON.stringify(_result))
	if _log != null:
		_log.close()
	get_tree().quit(code)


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
	_note("TIMEOUT: " + label)
	return false


func _save(name: String) -> void:
	await _frames(6)
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	_note("png %s %s" % [name, str(error)])


func _click_button(button: Button) -> void:
	var point: Vector2 = button.get_global_rect().get_center()
	_note("click %s at %s visible=%s disabled=%s" % [button.text, str(point), str(button.is_visible_in_tree()), str(button.disabled)])
	var motion: InputEventMouseMotion = InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	Input.parse_input_event(motion)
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

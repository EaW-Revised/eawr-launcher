extends SceneTree
## Issue 20 pictures: the shipped main scene with the stay-open launch arguments, driven only through the files EAWR.exe
## writes (launcher/game-running.json, launcher/launch-result.json). The game itself is synthetic: no game runs.
##   godot --path project --resolution 1200x800 -s res://tests/capture_running.gd -- --out=<folder> --user-data=<U>
##       --eawr-launch-loop=<U>/launcher/next-action.json --eawr-launch-loop-stay-open=<U>/launcher/game-running.json
## (the arguments EAWR.exe gives the manager; main._ready reads them, U is an isolated folder)
## Needs a real renderer and EAWR_CAPTURE_SANDBOX=1 (isolated APPDATA): it writes into the given user-data folder.

var _out: String = ""
var _user_data: String = ""
var _main: Control = null
var _manager: ManagerScreen = null


func _initialize() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
		elif argument.begins_with("--user-data="):
			_user_data = argument.trim_prefix("--user-data=")
	_capture.call_deferred()


func _capture() -> void:
	if _out.is_empty() or _user_data.is_empty() or DisplayServer.get_name() == "headless":
		print("CAPTURE-NEEDS --out=<folder> --user-data=<folder> and a renderer")
		quit(2)
		return
	if OS.get_environment("EAWR_CAPTURE_SANDBOX") != "1":
		print("CAPTURE-REFUSED set EAWR_CAPTURE_SANDBOX=1 and use an isolated user-data folder (APPDATA)")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	DirAccess.make_dir_recursive_absolute(_user_data.path_join("launcher"))
	_main = (load("res://main.tscn") as PackedScene).instantiate() as Control
	root.add_child(_main)
	root.size = Vector2i(1200, 800)
	_manager = _main.get_node("%Manager") as ManagerScreen
	var launcher: GameLauncher = _main.get("_launcher") as GameLauncher
	var state_path: String = str(launcher.options.get("--eawr-launch-loop-stay-open", ""))
	if state_path.is_empty() or _manager.model.instances == null:
		print("CAPTURE-NEEDS the stay-open launch arguments")
		quit(2)
		return
	var result_path: String = state_path.get_base_dir().path_join("launch-result.json")
	_fill()
	var model: ManagerModel = _manager.model
	# Play: the real stay-open request (the manager stays open), then EAWR.exe's running state for it.
	check(launcher.play(model.selected, ""), "stay-open Play accepted")
	check(not launcher.should_quit, "manager stays open")
	_write(state_path, {"profile": "synthetic-a", "pid": OS.get_process_id()})
	model.service_locks = {"synthetic-a": [1.0]}  # what the service's profile.locks answers for a verified instance 1
	await _seconds(2.5)
	_report("running")
	await _save("01-running-profile-locked")
	_select(1)
	await _seconds(0.5)
	_report("other")
	await _save("02-other-profile-editable")
	_select(0)
	# Exit: EAWR.exe removes the state and writes the result.
	model.service_locks = {}
	DirAccess.remove_absolute(state_path)
	_write(result_path, {"profile": "synthetic-a", "status": "finished", "exit_code": 0})
	await _seconds(2.5)
	_report("exited")
	await _save("03-after-exit-editable")
	DirAccess.remove_absolute(result_path)
	_main.queue_free()
	await process_frame
	quit(0)


func check(condition: bool, what: String) -> void:
	print("CAPTURE-CHECK %s %s" % ["ok" if condition else "FAILED", what])


func _report(stage: String) -> void:
	var model: ManagerModel = _manager.model
	print("CAPTURE-STATE " + JSON.stringify({"stage": stage, "selected": model.selected.get("id"), "game_profile": model.game_profile,
		"selected_locked": model.selected_locked(), "load_order_locked": (_manager.get_node("%Layers") as LoadOrderTree).locked,
		"save_launch_disabled": (_manager.get_node("%SaveLaunch") as Button).disabled, "rows": model.instances.rows.size()}))


func _fill() -> void:
	var model: ManagerModel = _manager.model
	model.client.state = ModsServiceClient.State.READY
	model.game = {"root": "<synthetic>/game", "kind": "synthetic"}
	model.game_checked = true
	model.discovery_complete = true
	model.loaded = true
	model.first_run = false
	model.records.clear()
	var names: Array[String] = ["Synthetic Fleet Pack", "Synthetic Balance Patch", "Synthetic Campaign"]
	for index: int in 3:
		model.records.append({"key": "mods:Demo%s" % index, "name": names[index], "root": "<synthetic>/Demo%s" % index,
			"kind": "mods-folder", "state": "installed", "version": "1.0", "why": "player", "parents": [], "modinfo": {"name": names[index]}})
	model.layer_rows = model.records.duplicate(true)
	model.selected_status = "ok"
	model.selected_launchable = true
	model.profiles = [{"id": "synthetic-a", "name": "Running profile", "status": "ok"},
		{"id": "synthetic-b", "name": "Other profile", "status": "ok"}]
	_select(0)
	for window: Node in _main.find_children("*", "Window", true, false):
		if not (window is PopupMenu):
			(window as Window).hide()


func _select(index: int) -> void:
	var model: ManagerModel = _manager.model
	var layers: Array[Dictionary] = []
	for record: Dictionary in model.records.slice(index, index + 2):
		layers.append({"key": record["key"], "root": record["root"]})
	var row: Dictionary = ManagerState.object(model.profiles[index])
	model.selected = {"id": row["id"], "name": row["name"], "layers": layers, "order_source": "manual", "separators": [],
		"launch": {"frame_rate_limit": null}}
	_manager.render()


func _seconds(seconds: float) -> void:
	await create_timer(seconds).timeout


func _write(path: String, data: Dictionary) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func _save(name: String) -> void:
	for frame: int in 8:
		await process_frame
	RenderingServer.force_draw()
	var error: Error = root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("CAPTURE-PNG ", name, " ", error)

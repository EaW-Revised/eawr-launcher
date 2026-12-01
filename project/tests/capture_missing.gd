extends Node
## Offline picture of the #73 refusal: Play with two enabled mods missing (and one disabled missing mod that does not block).
##   godot --path project --resolution 1200x800 res://tests/capture_missing.tscn -- --out=<folder>
## Needs a real renderer. Refuses to run unless EAWR_CAPTURE_SANDBOX=1 (isolated user data).

var _out: String = ""
var _main: Control = null
var _manager: ManagerScreen = null


func _ready() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
	_capture.call_deferred()


func _capture() -> void:
	if _out.is_empty() or DisplayServer.get_name() == "headless":
		print("CAPTURE-NEEDS --out=<folder> and a renderer")
		get_tree().quit(2)
		return
	if OS.get_environment("EAWR_CAPTURE_SANDBOX") != "1":
		print("CAPTURE-REFUSED set EAWR_CAPTURE_SANDBOX=1 and use an isolated user-data folder (APPDATA)")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	_main = (load("res://main.tscn") as PackedScene).instantiate() as Control
	get_tree().root.add_child(_main)
	get_tree().root.size = Vector2i(1200, 800)
	_manager = _main.get_node("%Manager") as ManagerScreen
	_fill()
	var launched: Array[int] = [0]
	_manager.model.play_requested.connect(func(_profile: Dictionary, _root: String) -> void: launched[0] += 1)
	_manager.model.save_launch(60, true)
	_manager.render()
	var play: Button = _manager.find_child("Play", true, false) as Button
	print("CAPTURE-REFUSAL banner=", _manager.model.banner, " launched=", launched[0],
		" play_disabled=", play != null and play.disabled, " tooltip=", "" if play == null else play.tooltip_text)
	await _save("01-play-refused-missing-mods")
	get_tree().quit(0 if launched[0] == 0 and not _manager.model.banner.is_empty() else 1)


func _fill() -> void:
	var model: ManagerModel = _manager.model
	model.client.state = ModsServiceClient.State.READY
	model.game = {"root": "<synthetic>/game", "kind": "synthetic"}
	model.game_checked = true
	model.discovery_complete = true
	model.loaded = true
	model.first_run = false
	model.records.clear()
	var names: Array[String] = ["Empire at War: Remake 4.0", "Remake 4.0 FFT patch", "Thrawns Revenge 3.1", "Old unit pack"]
	var keys: Array[String] = ["mods:Remake40", "mods:Fft", "mods:Thrawn", "mods:OldPack"]
	var states: Array[String] = ["installed", "missing", "missing", "missing"]
	var layers: Array[Dictionary] = []
	for index: int in keys.size():
		model.records.append({"key": keys[index], "name": names[index], "root": "<synthetic>/Demo%s" % index, "kind": "mods-folder",
			"state": states[index], "version": "1.0", "why": "player", "parents": [], "modinfo": {"name": names[index]}})
		layers.append({"key": keys[index], "root": "<synthetic>/Demo%s" % index, "enabled": index != 3})
	model.layer_rows = model.records.duplicate(true)
	model.selected_status = "ok"
	model.selected_launchable = true
	model.selected = {"id": "synthetic", "name": "Missing mods", "layers": layers, "order_source": "manual",
		"separators": [], "launch": {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": null}}
	model.profiles = [{"id": "synthetic", "name": "Missing mods", "status": "ok"}]
	_manager.render()
	for window: Node in _main.find_children("*", "Window", true, false):
		if not (window is PopupMenu):
			(window as Window).hide()


func _save(name: String) -> void:
	for frame: int in 8:
		await get_tree().process_frame
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("CAPTURE-PNG ", name, " ", error)

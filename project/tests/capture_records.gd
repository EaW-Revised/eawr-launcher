extends SceneTree
## Synthetic, offline capture of the Records pane with long names and a wide error banner.
## Usage: godot --path project --script res://tests/capture_records.gd -- WIDTHxHEIGHT out.png


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var arguments: PackedStringArray = OS.get_cmdline_user_args()
	var size_text: PackedStringArray = (arguments[0] if arguments.size() > 0 else "1280x720").split("x")
	var target: String = arguments[1] if arguments.size() > 1 else "user://records.png"
	var scene: PackedScene = load("res://main.tscn")
	var main: Control = scene.instantiate() as Control
	root.add_child(main)
	root.size = Vector2i(int(size_text[0]), int(size_text[1]))
	var manager: ManagerScreen = main.get_node("%Manager") as ManagerScreen
	var model: ManagerModel = manager.model
	model.client.state = ModsServiceClient.State.READY
	model.client.hello_result = {"protocol": {"major": 1, "minor": 11},
		"capabilities": ["records.index", "records.get", "records.cancel"]}
	model.game = {"root": "<synthetic>/game", "kind": "synthetic"}
	model.game_checked = true
	model.discovery_complete = true
	model.loaded = true
	model.selected_status = "ok"
	model.selected_launchable = true
	var names: Array[String] = ["French Fried Taters EAW Remake + Clone Wars Hybrid Extended Edition",
		"Empire at War Remake: Clone Wars Hybrid Overhaul and Balance", "Synthetic Base Pack"]
	var layers: Array[Dictionary] = []
	for index: int in 6:
		var key: String = "mods:Demo%s" % index
		model.records.append({"key": key, "name": names[index % 3], "root": "<synthetic>/Demo%s" % index,
			"kind": "mods-folder", "state": "installed", "version": "1.0", "why": "player", "parents": [], "metadata": {"modinfo": {"name": names[index % 3], "version": "1.0"}}})
		layers.append({"key": key, "root": "<synthetic>/Demo%s" % index})
	model.layer_rows = model.records.duplicate(true)
	model.selected = {"id": "synthetic-capture", "name": names[0], "layers": layers, "order_source": "player", "separators": [],
		"launch": {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": null}}
	model.profiles = [{"id": "synthetic-capture", "name": names[0], "status": "ok"}]
	model.banner = "EAWR-MODS-SVC-0011: the registry changed while the request ran, and the records index could not be completed for this chain; refresh and try again"
	manager.render()
	var view: RecordsView = manager.get_node("%Records") as RecordsView
	var tabs: TabContainer = view.get_parent().get_parent() as TabContainer
	tabs.set_tab_hidden(view.get_index(), false)
	tabs.current_tab = view.get_parent().get_index()
	view.records.rows = [
		{"id": "Good_Unit", "type": "SpaceUnit", "category": "game_objects", "layers": ["mods:Demo0", "mods:Demo1", "mods:Demo2"]},
		{"id": "Loop_A", "type": "SpaceUnit", "category": "game_objects", "layers": ["mods:Demo1"],
			"diagnostic": {"code": "EAWR-DATA-0001", "message": "Variant cycle: Loop_A -> Loop_B -> Loop_A"}}]
	view.records.total = 2
	view.records.pending = false
	view.records.progress = -1.0
	view.records.note = "2 records - page 1"
	view.records.counts = {"own": 2}
	view.records.layer_order = ["mods:Demo0", "mods:Demo1"] as Array[String]
	view.render()
	if arguments.size() > 2 and arguments[2] == "popout":
		var popout: TabsPopOut = (view.owner.get_node("%ProfilesAndPlay") as VisibleSplit).popout
		popout.pop_out()
		popout.window.size = Vector2i(mini(900, root.size.x - 40), mini(560, root.size.y - 40))
		popout.window.position = Vector2i(20, 20)
	for frame: int in 10:
		await process_frame
	if DisplayServer.get_name() == "headless":
		print("CAPTURE-NO-RENDERER")
		quit(2)
		return
	await RenderingServer.frame_post_draw
	var error: Error = root.get_texture().get_image().save_png(target)
	print("CAPTURE-PNG ", error, " ", target)
	quit(0 if error == OK else 1)

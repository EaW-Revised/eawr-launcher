extends SceneTree
## Synthetic, offline capture of the shipped main scene at its minimum supported viewport.


func _initialize() -> void:
	_capture.call_deferred()


func _capture() -> void:
	var scene: PackedScene = load("res://main.tscn")
	var main: Control = scene.instantiate() as Control
	root.add_child(main)
	root.size = Vector2i(1280, 720)
	var manager: ManagerScreen = main.get_node("%Manager") as ManagerScreen
	var model: ManagerModel = manager.model
	model.client.state = ModsServiceClient.State.READY
	model.game = {"root": "<synthetic>/game", "kind": "synthetic"}
	model.game_checked = true
	model.discovery_complete = true
	model.loaded = true
	model.selected_status = "ok"
	model.selected_launchable = true
	var layers: Array[Dictionary] = []
	for index: int in 18:
		var key: String = "mods:Demo%s" % index
		var name: String = str(["Frontier Fleets", "Campaign Balance", "Synthetic Base Pack"][index % 3]) + " %s" % (index + 1)
		model.records.append({"key": key, "name": name, "root": "<synthetic>/Demo%s" % index,
			"kind": "mods-folder", "state": "installed", "version": "1.0", "why": "player",
			"parents": [{"key": "mods:Demo17", "reason": "synthetic modinfo"}], "modinfo": {"name": name}})
		layers.append({"key": key, "root": "<synthetic>/Demo%s" % index})
	model.layer_rows = model.records.duplicate(true)
	model.selected = {"id": "synthetic-capture", "name": "Synthetic preview", "layers": layers,
		"order_source": "player", "separators": [{"before": 0, "label": "Fleet changes"}, {"before": 5, "label": "Campaign"}],
		"launch": {"mode": "front-end", "render_thread": "safe", "frame_rate_limit": null}}
	model.profiles = [{"id": "synthetic-capture", "name": "Synthetic preview", "status": "ok"}]
	(main.get_node("%StatusLabel") as MiddleLabel).full_text = "Offline synthetic preview"
	(main.get_node("%DetailsLabel") as Label).hide()
	manager.render()
	(manager.get_node("%Layers") as Tree).get_root().get_child(1).select(LoadOrderTree.COL_NAME)
	(manager.get_node("%LoadOrder") as LoadOrderEditor)._selection_changed()
	for frame: int in 8:
		await process_frame
	var list: Tree = manager.get_node("%Layers") as Tree
	var visible_mods: int = 0
	var row: TreeItem = list.get_root().get_first_child()
	while row != null:
		var area: Rect2 = list.get_item_area_rect(row)
		if row.get_metadata(0) is int and area.position.y >= 0 and area.end.y <= list.size.y:
			visible_mods += 1
		row = row.get_next()
	var rect: Rect2 = manager.get_global_rect()
	print("CAPTURE-LAYOUT " + JSON.stringify({"manager": str(rect), "viewport": str(root.size),
		"minimum": str(manager.get_combined_minimum_size()), "fully_visible_mod_rows": visible_mods}))
	if DisplayServer.get_name() == "headless":
		print("CAPTURE-NO-RENDERER")
		quit(2)
		return
	await RenderingServer.frame_post_draw
	var picture: Image = root.get_texture().get_image()
	var error: Error = picture.save_png("res://../main-screen.png")
	print("CAPTURE-PNG ", error)
	model.client.shutdown()
	main.queue_free()
	await process_frame
	quit(0 if error == OK and visible_mods >= 12 else 1)

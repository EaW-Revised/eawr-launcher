extends Node
## Offline, synthetic pictures of the mod list with icons and the Details header (#8867), 1200x800.
##   godot --path project --resolution 1200x800 res://tests/capture_icons.tscn -- --out=<folder>
## Needs a real renderer (not --headless). Writes <folder>/icons-list-details-picture.png and
## icons-list-details-tile.png. The mod folders are made in a temporary user-data folder and removed again.

const BASE: String = "user://capture-icons"
const MODS: Array[Array] = [
	["Thrawns Revenge 3.1", "ico+splash", "TRIcon-missing.ico"],
	["Remake 4.0 FFT patch", "promo", ""],
	["The Clone Wars Mod", "none", ""],
	["Fixed Sounds", "none", ""],
	["Broken Picture Mod", "broken", ""],
	["RaW", "ico", ""],
]

var _out: String = ""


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
	DirAccess.make_dir_recursive_absolute(_out)
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate() as Control
	get_tree().root.add_child(main)
	get_tree().root.size = Vector2i(1200, 800)
	var manager: ManagerScreen = main.get_node("%Manager") as ManagerScreen
	var editor: LoadOrderEditor = manager.get_node("%LoadOrder") as LoadOrderEditor
	_fill(manager)
	editor.extras.icons.cache_folder = BASE.path_join("cache")
	manager.render()
	for window: Node in main.find_children("*", "Window", true, false):
		(window as Window).hide()
	(main.get_node("%DetailsLabel") as Label).hide()
	var tree: Tree = manager.get_node("%Layers") as Tree
	var wait: int = 0
	while wait < 600 and not _all_loaded(editor):
		await get_tree().process_frame
		OS.delay_msec(10)
		wait += 1
	await _frames()
	await _select(tree, editor, 0)
	await _save("icons-list-details-picture")
	await _select(tree, editor, 2)
	await _save("icons-list-details-tile")
	_wipe(BASE)
	get_tree().quit(0)


func _all_loaded(editor: LoadOrderEditor) -> bool:
	return editor.extras.icons.has_picture("mods:Demo0") and editor.extras.icons.has_picture("mods:Demo1") and editor.extras.icons.has_picture("mods:Demo5")


func _select(tree: Tree, editor: LoadOrderEditor, index: int) -> void:
	var row: TreeItem = tree.get_root().get_first_child()
	while row != null:
		if row.get_metadata(0) is int and int(str(row.get_metadata(0))) == index:
			row.select(LoadOrderTree.COL_NAME)
			break
		row = row.get_next()
	editor._selection_changed()
	await _frames()


func _fill(manager: ManagerScreen) -> void:
	var model: ManagerModel = manager.model
	model.client.state = ModsServiceClient.State.READY
	model.game = {"root": "<synthetic>/game", "kind": "synthetic"}
	model.game_checked = true
	model.discovery_complete = true
	model.loaded = true
	model.selected_status = "ok"
	model.selected_launchable = true
	var layers: Array[Dictionary] = []
	for index: int in MODS.size():
		var spec: Array = MODS[index]
		var root: String = _make(index, str(spec[1]))
		var key: String = "mods:Demo%s" % index
		model.records.append({"key": key, "name": str(spec[0]), "root": root, "kind": "mods-folder", "state": "installed",
			"version": "1.0", "why": "player", "parents": [], "metadata": {"modinfo": {"name": str(spec[0]), "icon": str(spec[2])}}})
		layers.append({"key": key, "root": root})
	model.layer_rows = model.records.duplicate(true)
	model.selected = {"id": "synthetic", "name": "Remake 4.0 + FFT - Patched", "layers": layers, "order_source": "player",
		"separators": [], "launch": {"mode": "front-end", "render_thread": "safe", "frame_rate_limit": null}}
	model.profiles = [{"id": "synthetic", "name": "Remake 4.0 + FFT - Patched", "status": "ok"}]


func _make(index: int, kind: String) -> String:
	var root: String = BASE.path_join("mod%s" % index)
	DirAccess.make_dir_recursive_absolute(root)
	if kind == "ico+splash" or kind == "ico":
		_save_bytes(root.path_join("Icon.ico"), _ico(_art(64, Color("c9482b"), Color("f2b134"))))
	if kind == "ico+splash":
		_art(512, Color("1f5fa8"), Color("78c6e8")).save_png(root.path_join("splash.png"))
	if kind == "promo":
		_art(256, Color("2e8b57"), Color("d8e86b")).save_png(root.path_join("Promo.png"))
	if kind == "broken":
		_save_bytes(root.path_join("logo.png"), PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]))
	return root


func _art(side: int, from: Color, to: Color) -> Image:
	var image: Image = Image.create(side, side, false, Image.FORMAT_RGBA8)
	for y: int in side:
		for x: int in side:
			var inside: bool = Vector2(x, y).distance_to(Vector2(side / 2.0, side / 2.0)) < side * 0.36
			image.set_pixel(x, y, to if inside else from.lerp(to, float(y) / side * 0.6))
	return image


func _ico(image: Image) -> PackedByteArray:
	var png: PackedByteArray = image.save_png_to_buffer()
	var head: PackedByteArray = PackedByteArray([0, 0, 1, 0, 1, 0, image.get_width(), image.get_height(), 0, 0, 1, 0, 32, 0])
	head.append_array(PackedByteArray([png.size() & 255, (png.size() >> 8) & 255, (png.size() >> 16) & 255, 0, 22, 0, 0, 0]))
	return head + png


func _save_bytes(path: String, bytes: PackedByteArray) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()


func _wipe(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub: String in DirAccess.get_directories_at(path):
		_wipe(path.path_join(sub))
	for file: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _frames() -> void:
	for frame: int in 8:
		await get_tree().process_frame


func _save(name: String) -> void:
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("CAPTURE-PNG ", name, " ", error)

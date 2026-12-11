extends OrderTestCase
## Owner 12-01 (kit K1201b): "where does Revised get its logo from? I tried adding an .ico file but it does not get
## picked up". The built-in Revised row now runs the mod icon-file rules (ModIconFiles.candidates) on its own
## folder: an .ico in Revised/ or Revised/Data is its icon; the grey "R" placeholder only when nothing is found.

var _icons: IconTestCase = IconTestCase.new()


func _revised_folder(name: String) -> String:
	return ProjectSettings.globalize_path(_icons._folder("revised-" + name))


func _builtin_model(root: Variant) -> ManagerModel:
	for line: String in FileAccess.get_file_as_string("res://tests/transcripts/model_methods_1_8.jsonl").split("\n", false):
		var entry: Dictionary = ManagerModel.object(JSON.parse_string(line))
		var message: Dictionary = ManagerModel.object(entry.get("msg"))
		if entry.get("dir") == "s2c" and int(str(message.get("id", -1))) in [1, 7]:
			_draft_responses[int(str(message["id"]))] = message
	var hello_result: Dictionary = ManagerModel.object(_draft_responses[1]["result"])
	hello_result["capabilities"] = ["game.find", "mods.discover", "profile.list", "profile.load", "profile.save", "profile.delete",
		"chain.resolve", "chain.check", "shutdown", "settings.set_builtin_layer"]
	_draft_protocol = "1.8"
	var result: Dictionary = ManagerModel.object(_draft_responses[7]["result"])
	var rows: Array[Dictionary] = ManagerModel.rows(result.get("rows"))
	for row: Dictionary in rows:
		if row.get("key") == OrderListRows.REVISED:
			row["root"] = root
			if root != null:
				row["state"] = "installed"
				row.erase("note")
	result["rows"] = rows
	return _open([], true)


## The placeholder's neutral grey, allowing for the 8-bit tile image.
static func _grey(pixel: Color) -> bool:
	var want: Color = ModIconTiles.NEUTRAL
	return absf(pixel.r - want.r) < 0.01 and absf(pixel.g - want.g) < 0.01 and absf(pixel.b - want.b) < 0.01


func _revised_row(tree: Tree) -> TreeItem:
	var row: TreeItem = tree.get_root().get_first_child()
	while row != null:
		if row.get_metadata(0) is String and row.get_metadata(0) == OrderListRows.REVISED:
			return row
		row = row.get_next()
	return null


func test_ico_in_the_revised_folder_is_its_icon() -> void:
	var root: String = _revised_folder("root")
	_icons._write(root.path_join("Revised.ico"), _icons._ico_with_png(32, Color.RED))
	var store: ModIconStore = _icons._store()
	var result: Dictionary = store.load_now({"key": OrderListRows.REVISED, "root": root, "icon": ""})
	var small: Image = result["small"]
	check(small != null and small.get_pixel(12, 12).r > 0.9, "the .ico in Revised/ gives the 24 px icon")
	check_equal(result["source"], "Revised.ico", "Details names the file")
	store.free()
	_icons._wipe(root)


func test_ico_in_revised_data_is_its_icon() -> void:
	var root: String = _revised_folder("data")
	_icons._write(root.path_join("Data").path_join("Revised.ico"), _icons._ico_with_png(32, Color.BLUE))
	var store: ModIconStore = _icons._store()
	var result: Dictionary = store.load_now({"key": OrderListRows.REVISED, "root": root, "icon": ""})
	var small: Image = result["small"]
	check(small != null and small.get_pixel(12, 12).b > 0.9, "the .ico in Revised/Data gives the icon")
	store.free()
	_icons._wipe(root)


func test_no_picture_keeps_the_r_placeholder() -> void:
	var root: String = _revised_folder("empty")
	var store: ModIconStore = _icons._store()
	check(_icons._empty(store.load_now({"key": OrderListRows.REVISED, "root": root, "icon": ""})), "nothing found, nothing loaded")
	check_equal(ModIconTiles.text_of(OrderListRows.REVISED, "Revised"), "R", "the tile keeps its R")
	check_equal(ModIconTiles.color_of(OrderListRows.REVISED), ModIconTiles.NEUTRAL, "and its neutral grey")
	var tile: Texture2D = store.small_texture(OrderListRows.REVISED, "Revised")
	check(tile != null and _grey(tile.get_image().get_pixel(12, 12)), "the list shows the grey placeholder")
	store.free()
	_icons._wipe(root)


func test_revised_row_asks_for_its_folder_and_shows_the_file() -> void:
	var root: String = _revised_folder("row")
	_icons._write(root.path_join("Revised.ico"), _icons._ico_with_png(32, Color.RED))
	var model: ManagerModel = _builtin_model(root)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	_show_advanced(editor)
	var tree: Tree = screen.get_node("%Layers") as Tree
	var row: TreeItem = _revised_row(tree)
	check(row != null, "the built-in Revised row is shown")
	check_equal(editor.extras.icons._known.get(OrderListRows.REVISED), root + "|", "the Revised folder is looked up like a mod's")
	var placeholder: Image = row.get_icon(2).get_image() if row != null else null
	check(placeholder != null and _grey(placeholder.get_pixel(12, 12)), "the R tile stands in until the file is read")
	editor.extras.icons.apply(editor.extras.icons.load_now({"key": OrderListRows.REVISED, "root": root, "icon": ""}))
	row = _revised_row(tree)
	check(row != null and row.get_icon(2).get_image().get_pixel(12, 12).r > 0.9, "the .ico replaces the R tile")
	check(str(editor.extras.icons._known.get(OrderListRows.FOC, "")).begins_with("files|"), "Forces of Corruption still takes its exe icon")
	check(str(editor.extras.icons._known.get(OrderListRows.EAW, "")).begins_with("files|"), "Empire at War still takes its exe icon")
	screen.free()
	_finish(model)
	_icons._wipe(root)


func test_missing_revised_folder_reads_nothing() -> void:
	var model: ManagerModel = _builtin_model(null)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	_show_advanced(editor)
	check_equal(OrderListRows.revised_root({"root": null}), "", "a null root is no folder")
	check_equal(editor.extras.icons._known.get(OrderListRows.REVISED), "|", "asked once with no folder: no file job")
	check(not editor.extras.icons.has_picture(OrderListRows.REVISED), "the R placeholder stays")
	screen.free()
	_finish(model)

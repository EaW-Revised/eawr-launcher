extends TestCase
## The Conflicts tab's file view (game#10289): folder tree, counts, filters, skipped archives and what it asks for.


class Source extends ConflictSource:
	var rows: Dictionary = {}

	func layers() -> Array[String]:
		return ["rem", "cwh"]

	func layer_name(key: String) -> String:
		return key.to_upper()

	func entries(layer: String, section: String) -> Array[Dictionary]:
		var result: Array[Dictionary] = []
		var found: Array = rows.get(layer + "." + section, [])
		result.assign(found)
		return result


static func _entry(path: String, other: String = "", archive: String = "", identical: bool = false) -> Dictionary:
	return {"path": path, "other": other, "archive": archive, "reason": "replaced" if not archive.is_empty() else "", "identical": identical}


func _source() -> Source:
	var source: Source = Source.new()
	var wins: Array[Dictionary] = []
	for index: int in 6:
		wins.append(_entry("data/art/textures/ship_%d.dds" % index, "rem", "", index == 0))
	wins.append(_entry("data/scripts/ai/plan.lua", "eaw"))
	source.rows["cwh.wins"] = wins
	source.rows["cwh.dead"] = [_entry("data/scripts/a.lua", "fft", "Config.meg"), _entry("data/xml/units/b.xml", "fft")]
	source.rows["cwh.only"] = [_entry("data/audio/voice.wav")]
	return source


func test_the_tree_merges_chains_counts_and_keeps_a_skipped_archive_apart() -> void:
	var source: Source = _source()
	var root: ConflictTree = ConflictTree.build(source.entries("cwh", "wins"))
	var data: ConflictTree = root.shown_folders()[0]
	check_equal([data.name, data.count, data.other_text(source)], ["data", 7, "several"], "the shared folder")
	var names: Array = data.shown_folders().map(func(node: ConflictTree) -> String: return node.name)
	check_equal(names, ["art/textures", "scripts/ai"], "one-child chains share a row")
	check(not data.shown_folders()[0].starts_open(), "six files start closed")
	check(data.shown_folders()[1].starts_open(), "one file starts open")
	var dead: ConflictTree = ConflictTree.build(source.entries("cwh", "dead"))
	var archive: ConflictTree = dead.shown_folders()[0]
	check_equal([archive.name, archive.archive_reason, archive.count], ["Config.meg", "replaced", 1], "the archive is one line, first")
	check(not archive.starts_open(), "and starts closed even with few files")
	check_equal(ConflictTree.middle("objectscript_bombardment_empire.lua", 20).length(), 20, "cut to the room")
	check(ConflictTree.middle("objectscript_bombardment_empire.lua", 20).ends_with(".lua"), "keeps the extension")


func test_filter_against_and_identical_apply_to_every_section() -> void:
	var view: ConflictFilesView = _view()
	check_equal(_heads(view), "Wins over +7 files | Loses to 0 files | Never read -2 files | No conflicts 1 file", "all sections")
	view.hide_identical.button_pressed = true
	check_equal(_heads(view).get_slice(" | ", 0), "Wins over +6 files", "the identical copy is hidden")
	view.filter.text = "plan"
	view.refresh()
	check_equal(_heads(view), "Wins over +1 file | Loses to 0 files | Never read 0 files | No conflicts 0 files", "one filter")
	view.filter.text = ""
	view.against.select(1)
	view.refresh()
	check_equal(view.against_key(), "rem", "against one mod")
	check_equal(_heads(view), "Wins over +5 files | Loses to 0 files | Never read 0 files | No conflicts 0 files", "only its files")
	view.free()


func test_a_folder_selection_and_activation_say_what_is_wanted() -> void:
	var view: ConflictFilesView = _view()
	var opened: Array[String] = []
	var played: Array = []
	view.open_requested.connect(func(path: String, layer: String) -> void: opened.append(layer + ":" + path))
	view.play_requested.connect(func(path: String, _layer: String, used: bool) -> void: played.append([path, used]))
	var wins: TreeItem = view.tree.get_root().get_first_child()
	var data: TreeItem = wins.get_first_child()
	data.collapsed = false # a folder of more than four files is built when it opens, a moment later
	await _settle()
	var textures: TreeItem = data.get_first_child()
	textures.select(0)
	check_equal(view.selected_files().size(), 6, "a folder stands for its files")
	textures.collapsed = false
	await _settle()
	view.tree.deselect_all()
	textures.get_first_child().select(0)
	view.activate_selected()
	check_equal(opened, ["cwh:data/art/textures/ship_0.dds"], "a file opens")
	var only: TreeItem = wins.get_next().get_next().get_next()
	only.collapsed = false
	await _settle()
	view.tree.deselect_all()
	var sound: TreeItem = only.get_first_child()
	while sound.get_first_child() != null:
		sound.collapsed = false
		await _settle()
		sound = sound.get_first_child()
	sound.select(0)
	view.activate_selected()
	check_equal(opened.back(), "cwh:data/audio/voice.wav", "a sound opens like any file")
	view.popup_menu()
	view.menu.id_pressed.emit(1)
	check_equal(played, [["data/audio/voice.wav", true]], "and its menu plays the used copy")
	view.menu.hide()
	view.free()


## One frame: a folder that was just opened fills its rows after the tree is done with the click that opened it.
func _settle() -> void:
	await (Engine.get_main_loop() as SceneTree).process_frame


func _view() -> ConflictFilesView:
	var view: ConflictFilesView = ConflictFilesView.new()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(view)
	view.hide_identical.button_pressed = false # the sections' full counts are what these tests read
	view.bind(_source())
	view.show_layer("cwh")
	return view


func _heads(view: ConflictFilesView) -> String:
	var heads: PackedStringArray = PackedStringArray()
	var item: TreeItem = view.tree.get_root().get_first_child()
	while item != null:
		heads.append("%s %s" % [item.get_text(0), item.get_text(1)])
		item = item.get_next()
	return " | ".join(heads)


func test_copies_differing_only_in_layout_count_as_identical() -> void:
	var texts: Dictionary = {"a": "x = 1\n", "b": "x=1 -- same\n", "c": "x = 2\n"}
	var check_copies: IdenticalCheck = IdenticalCheck.new(func(_profile: String, id: String, done: Callable) -> void:
		var text: String = texts[id]
		done.call(text.to_utf8_buffer(), "", ""))
	check_copies.threaded = false
	var entries: Array[Dictionary] = [
		{"path": "a.lua", "copy_id": "a", "other_copy_id": "b"},
		{"path": "b.lua", "copy_id": "a", "other_copy_id": "c"},
		{"path": "c.dds", "copy_id": "a", "other_copy_id": "b"}]
	check_copies.want("p", entries)
	var marked: Array = entries.map(func(entry: Dictionary) -> bool: return entry.get("identical", false) == true)
	check_equal(marked, [true, false, false], "layout only, another value, not a text file")
	check_equal(check_copies.pending(), 0, "nothing left")


func test_rows_arriving_after_an_empty_first_build_open_the_right_sections_and_folders() -> void:
	var source: Source = Source.new()
	var view: ConflictFilesView = ConflictFilesView.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(view)
	view.bind(source)
	view.show_layer("cwh") # the first build: nothing is there yet
	var full: Source = _source()
	source.rows = full.rows
	source.changed.emit()
	var root: TreeItem = view.tree.get_root()
	var wins: TreeItem = root.get_first_child()
	var dead: TreeItem = wins.get_next().get_next()
	var only: TreeItem = dead.get_next()
	check(not wins.collapsed and not dead.collapsed, "sections with files open")
	check(only.collapsed, "No conflicts stays closed")
	var archive: TreeItem = dead.get_first_child()
	var units: TreeItem = archive.get_next()
	check(archive.collapsed, "a skipped archive starts closed")
	check(not units.collapsed and units.get_first_child().get_metadata(0) != null, "a folder of one file starts open, with its file")
	var data: TreeItem = wins.get_first_child()
	check(data.collapsed, "a folder of seven files starts closed")
	view.refresh()
	check(not view.tree.get_root().get_first_child().collapsed, "building again does not remember a closed section")
	view.free()


func test_a_folder_shows_a_limited_number_of_files_and_more_on_request() -> void:
	var source: Source = Source.new()
	var wins: Array[Dictionary] = []
	for index: int in 620:
		wins.append(_entry("data/art/f%d.dds" % index, "rem"))
	source.rows["cwh.wins"] = wins
	var view: ConflictFilesView = ConflictFilesView.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(view)
	view.bind(source)
	view.show_layer("cwh")
	var folder: TreeItem = view.tree.get_root().get_first_child().get_first_child()
	folder.collapsed = false
	await _settle()
	check_equal(folder.get_child_count(), ConflictFilesView.FOLDER_ROWS + 1, "a page of files and the more row")
	var more: TreeItem = folder.get_child(folder.get_child_count() - 1)
	check_contains(more.get_text(0), "Show 120 more files", "says how many")
	view.tree.deselect_all()
	more.select(0)
	view.activate_selected()
	await _settle()
	check_equal(view.tree.get_root().get_first_child().get_first_child().get_child_count(), 620, "all files, no more row")
	view.free()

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
	data.collapsed = false # a folder of more than four files is built when it opens
	var textures: TreeItem = data.get_first_child()
	textures.select(0)
	check_equal(view.selected_files().size(), 6, "a folder stands for its files")
	textures.collapsed = false
	view.tree.deselect_all()
	textures.get_first_child().select(0)
	view.activate_selected()
	check_equal(opened, ["cwh:data/art/textures/ship_0.dds"], "a file opens")
	var only: TreeItem = wins.get_next().get_next().get_next()
	only.collapsed = false
	view.tree.deselect_all()
	var sound: TreeItem = only.get_first_child()
	while sound.get_first_child() != null:
		sound.collapsed = false
		sound = sound.get_first_child()
	sound.select(0)
	view.activate_selected()
	check_equal(opened.back(), "cwh:data/audio/voice.wav", "a sound opens like any file")
	view.popup_menu(Vector2.ZERO)
	view.menu.id_pressed.emit(1)
	check_equal(played, [["data/audio/voice.wav", true]], "and its menu plays the used copy")
	view.menu.hide()
	view.free()


func _view() -> ConflictFilesView:
	var view: ConflictFilesView = ConflictFilesView.new()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(view)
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
	var entries: Array[Dictionary] = [
		{"path": "a.lua", "copy_id": "a", "other_copy_id": "b"},
		{"path": "b.lua", "copy_id": "a", "other_copy_id": "c"},
		{"path": "c.dds", "copy_id": "a", "other_copy_id": "b"}]
	check_copies.want("p", entries)
	var marked: Array = entries.map(func(entry: Dictionary) -> bool: return entry.get("identical", false) == true)
	check_equal(marked, [true, false, false], "layout only, another value, not a text file")
	check_equal(check_copies.pending(), 0, "nothing left")

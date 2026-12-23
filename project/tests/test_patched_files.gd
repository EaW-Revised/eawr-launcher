extends OrderTestCase
## Files that a submod changes with a patch (mods service 1.21) in the file view: the submod wins over the mod whose file
## it patches, says with which feature, and shows whose value counts.

const PATH: String = "data/xml/constants.xml"


static func _edit(place: String, before: String, after: String, from: Variant = null, action: String = "set") -> Dictionary:
	return {"action": action, "place": place, "before": before, "after": after, "replaces": from}


static func _feature(name: String, edits: Array, changes: float = -1.0) -> Dictionary:
	return {"feature": name, "changes": changes if changes >= 0.0 else float(edits.size()), "edits": edits}


static func _item(path: String, other: String, own: Variant, others: Variant, partial: bool = false) -> Dictionary:
	return {"path": path, "copy_id": path + "|mine", "size": 4.0, "archive": null, "other": other, "other_copy_id": path + "|" + other,
		"other_size": 4.0, "other_archive": null, "identical": false, "patches": own, "other_patches": others, "partial": partial}


## Sub (strongest) and Weak patch the same file of Mod, whose own copy beats Old's.
func _source(model: ManagerModel, pages: Dictionary) -> ServiceConflictSource:
	var source: ServiceConflictSource = ServiceConflictSource.new(model)
	var rows: Array = []
	for name: String in ["Sub", "Weak", "Mod", "Old"]:
		var row: Dictionary = {"row": "mods:" + name, "kind": "mod", "wins": 9.0, "loses": 9.0, "never_read": 0.0, "no_conflicts": 0.0}
		rows.append(row)
		source._rows[row["row"]] = row
		for section: String in ConflictSource.SECTIONS:
			var key: String = "mods:%s|%s" % [name, section]
			var list: Array = []
			for item: Dictionary in ManagerState.rows(pages.get(key, [])):
				list.append(source.entry_of(item, section, "mods:" + name))
			source._entries[key] = list
			source._asked[key] = true
			source._done[key] = true
	source.overview = {"rows": rows}
	source.ready = true
	return source


func _clash(model: ManagerModel) -> ServiceConflictSource:
	var weak: Array = [_feature("tray", [_edit("/C/Queue", "5", "9")])]
	var strong: Array = [_feature("queue", [_edit("/C/Queue", "9", "15", {"layer": "mods:Weak", "feature": "tray"}),
		_edit("/C/Range", "2000", "750")])]
	return _source(model, {
		"mods:Sub|wins": [_item(PATH, "mods:Mod", strong, null), _item(PATH, "mods:Weak", strong, weak, true)],
		"mods:Weak|wins": [_item(PATH, "mods:Mod", weak, null)],
		"mods:Weak|loses": [_item(PATH, "mods:Sub", weak, strong, true)],
		"mods:Mod|wins": [_item(PATH, "mods:Old", null, null)],
		"mods:Mod|loses": [_item(PATH, "mods:Sub", null, strong)],
		"mods:Old|loses": [_item(PATH, "mods:Mod", null, null)]})


func _view(source: ServiceConflictSource, layer: String, width: float = 1000.0) -> ConflictFilesView:
	var view: ConflictFilesView = ConflictFilesView.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(view)
	view.size = Vector2(width, 600.0)
	view.bind(source)
	view.show_layer(layer)
	return view


## The file rows of the first section, top to bottom.
func _files(view: ConflictFilesView, section: int = 0) -> Array[TreeItem]:
	var result: Array[TreeItem] = []
	var item: TreeItem = view.tree.get_root().get_child(section)
	var end: TreeItem = item.get_next()
	while item != null and item != end:
		if ManagerState.object(item.get_metadata(0)).has("entry"):
			result.append(item)
		item = item.get_next_in_tree()
	return result


func test_a_patched_file_is_a_win_over_the_mod_whose_file_it_changes() -> void:
	var model: ManagerModel = _open([], true)
	var edits: Array = [_edit("/C/Queue", "5", "15")]
	var source: ServiceConflictSource = _source(model, {
		"mods:Sub|wins": [_item(PATH, "mods:Mod", [_feature("queue", edits), _feature("tray", edits)], null),
			_item("data/xml/same.xml", "mods:Mod", [_feature("queue", [])], null)],
		"mods:Mod|loses": [_item(PATH, "mods:Sub", null, [_feature("queue", edits)])]})
	var view: ConflictFilesView = _view(source, "mods:Sub")
	check(view.hide_identical.button_pressed, "identical copies are hidden")
	check_equal(view.tree.get_root().get_child(0).get_text(1), "+2 files", "both count, also the one that already had the values")
	var rows: Array[TreeItem] = _files(view)
	check_equal(rows[0].get_text(3), "patched by queue, tray", "the Why column names the features")
	check_equal(rows[1].get_text(3), "patched by queue: the file already has these values", "and says when nothing was left to do")
	check_contains(rows[0].get_tooltip_text(0), "with this mod's changes in it", "what the game loads")
	check(rows[0].collapsed, "the changes are closed")
	check_equal(rows[0].get_child(0).get_text(0) + "|" + rows[0].get_child(0).get_text(2) + "|" + rows[0].get_child(0).get_text(3),
		"Queue|5 → 15|queue", "one line per change")
	check_contains(rows[0].get_child(0).get_tooltip_text(0), "/C/Queue\n5 → 15", "with the whole address in the tooltip")
	view.filter.text = "tray"
	view.refresh()
	check_equal(_files(view).size(), 1, "the filter finds a feature by its name")
	view.filter.text = ""
	view.show_layer("mods:Mod")
	check_equal(_files(view, 1)[0].get_text(3), "patched by queue", "the other side says the same")
	view.free()
	_finish(model)


func test_a_patched_file_is_never_an_identical_copy() -> void:
	var model: ManagerModel = _open([], true)
	var item: Dictionary = _item(PATH, "mods:Mod", [_feature("queue", [])], null)
	item["identical"] = true
	var source: ServiceConflictSource = _source(model, {"mods:Sub|wins": [item],
		"mods:Mod|loses": [_item(PATH, "mods:Sub", null, [_feature("queue", [])])],
		"mods:Old|loses": [_item(PATH, "mods:Mod", null, null)]})
	var entry: Dictionary = source.entries("mods:Sub", "wins")[0]
	check_equal([entry["identical"], IdenticalCheck.comparable(entry)], [false, false], "not by the service's mark, and it is not compared")
	var far: Dictionary = source.entries("mods:Old", "loses")[0]
	check_equal([far["other"], far["reason"]], ["mods:Sub", "patched by queue: the file already has these values"], "past the full copy to the patched file that is loaded")
	check(not IdenticalCheck.comparable(far), "nor from further below")
	_finish(model)


func test_two_patches_of_one_value_say_which_one_wins_and_why() -> void:
	var model: ManagerModel = _open([], true)
	var source: ServiceConflictSource = _clash(model)
	var weak_name: String = source.layer_name("mods:Weak")
	var view: ConflictFilesView = _view(source, "mods:Sub")
	var rows: Array[TreeItem] = _files(view)
	check_equal(rows.size(), 2, "over the mod, and over the other patch")
	check(not rows[0].collapsed, "a taken value is open from the start")
	check_equal(rows[0].get_child(0).get_text(2), "9 → 15", "the value of the weaker patch, and the one that counts")
	check_equal(rows[0].get_child(0).get_text(3), "queue beats tray of %s: the stronger mod wins" % weak_name, "who, over whom and why")
	check_equal(rows[0].get_child(0).get_custom_color(0), PatchWords.CLASH, "marked")
	check_equal([rows[1].get_text(2), rows[1].get_child_count()], [weak_name, 1], "against the other patch only what both set")
	check_equal(rows[1].get_text(3), "queue beats tray: both set the same, the stronger mod wins", "why")
	rows[0].collapsed = true
	view.refresh()
	check(_files(view)[0].collapsed, "a closed file stays closed")
	view.against.select(2)
	view.refresh()
	check_equal([view.against_key(), _files(view).size()], ["mods:Weak", 1], "against that mod")

	view.against.select(0)
	view.show_layer("mods:Weak")
	check_equal([_files(view, 0).size(), _files(view, 1).size()], [1, 1], "the weaker patch is used, but for that value")
	check_contains(_files(view, 1)[0].get_tooltip_text(0), "Both patches are used", "and says so")
	check_equal(_files(view, 1)[0].get_child(0).get_text(3), "queue beats tray of %s: the stronger mod wins" % weak_name, "same words from below")
	view.show_layer("mods:Mod")
	check_equal([_files(view, 0).size(), _files(view, 1).size()], [0, 1], "the patched mod's own file is not a win any more")
	view.free()
	_finish(model)


func test_two_features_of_one_submod_and_a_full_copy_over_a_patch() -> void:
	var model: ManagerModel = _open([], true)
	var patches: Array = [_feature("a", [_edit("/C/Queue", "5", "9")]),
		_feature("b", [_edit("/C/Queue", "9", "15", {"layer": "mods:Weak", "feature": "a"})])]
	var source: ServiceConflictSource = _source(model, {"mods:Weak|wins": [_item(PATH, "mods:Mod", patches, null)],
		"mods:Weak|loses": [], "mods:Sub|wins": [_item("data/xml/full.xml", "mods:Weak", null, patches)]})
	var words: Array[Dictionary] = PatchWords.lines("wins", source.entries("mods:Weak", "wins")[0], "mods:Weak", source)
	check_equal(words[1]["why"], "b beats a of the same mod: its file name comes later", "inside one submod")
	var full: Dictionary = source.entries("mods:Sub", "wins")[0]
	check_equal(full["reason"], "a full copy of the file is stronger, so the patches a, b have no effect", "a full copy hides the patches")
	var unused: Array[Dictionary] = PatchWords.lines("wins", full, "mods:Sub", source)
	check_equal([unused[1]["why"], unused[1]["clash"]], ["not used", false], "none of their values counts")
	_finish(model)


func test_a_full_copy_over_a_patch_is_the_reason_for_the_file_below_both() -> void:
	var model: ManagerModel = _open([], true)
	var tray: Array = [_feature("tray", [_edit("/C/Queue", "5", "9")])]
	var pad: Array = [_feature("pad", [_edit("/C/Range", "1", "2")])]
	# Sub holds a full copy, Weak and Mod patch Old's file below it.
	var source: ServiceConflictSource = _source(model, {
		"mods:Weak|loses": [_item("data/xml/a.xml", "mods:Sub", tray, null), _item(PATH, "mods:Sub", tray, null)],
		"mods:Mod|loses": [_item(PATH, "mods:Sub", pad, null)],
		"mods:Old|loses": [_item("data/xml/a.xml", "mods:Weak", null, tray), _item(PATH, "mods:Mod", null, pad), _item(PATH, "mods:Weak", null, tray)]})
	var rows: Array[Dictionary] = source.entries("mods:Old", "loses")
	check_equal(rows.map(func(row: Dictionary) -> String: return "%s>%s: %s" % [str(row["path"]).get_file(), row["other"], row["reason"]]),
		["a.xml>mods:Sub: a full copy of the file is stronger, so the patch tray has no effect",
		"constants.xml>mods:Sub: a full copy of the file is stronger, so the patches tray, pad have no effect"], "one row per file, and why")
	check(not PatchWords.patched(rows[0]), "no change rows: none of them counts")
	_finish(model)


func test_a_file_lists_every_patch_it_loses_to_the_strongest_first() -> void:
	var model: ManagerModel = _open([], true)
	var strong: Array = [_feature("queue", [_edit("/C/Queue", "9", "15", {"layer": "mods:Mod", "feature": "pad"})])]
	var weak: Array = [_feature("tray", [_edit("/C/Range", "1", "2", {"layer": "mods:Mod", "feature": "pad"})])]
	var pad: Array = [_feature("pad", [_edit("/C/Queue", "5", "9"), _edit("/C/Range", "3", "1")])]
	var others: Callable = func(source: ServiceConflictSource, layer: String) -> Array:
		return source.entries(layer, "loses").map(func(row: Dictionary) -> String: return "%s: %s" % [row["other"], row["reason"]])
	var clash: ServiceConflictSource = _source(model, {"mods:Mod|loses": [_item(PATH, "mods:Weak", pad, weak, true), _item(PATH, "mods:Sub", pad, strong, true)]})
	check_equal(others.call(clash, "mods:Mod"), ["mods:Sub: queue beats pad: both set the same, the stronger mod wins",
		"mods:Weak: tray beats pad: both set the same, the stronger mod wins"], "a patch that lost values to two others")
	# The same two over a full copy of Mod, which itself beats Old's.
	var over: ServiceConflictSource = _source(model, {"mods:Mod|loses": [_item(PATH, "mods:Weak", null, weak), _item(PATH, "mods:Sub", null, strong)],
		"mods:Old|loses": [_item(PATH, "mods:Mod", null, null)]})
	check_equal(others.call(over, "mods:Mod"), ["mods:Sub: patched by queue", "mods:Weak: patched by tray"], "a file that two submods patch")
	check_equal(others.call(over, "mods:Old"), ["mods:Sub: patched by queue"], "from below: the copy that is loaded")
	_finish(model)


func test_one_change_over_the_values_of_two_submods() -> void:
	var model: ManagerModel = _open([], true)
	var change: Dictionary = _edit("/C/U/B", "2", "3", {"layer": "mods:Weak", "feature": "tray"})
	change["also_replaces"] = [{"layer": "mods:Mod", "feature": "pad", "before": "4"}]
	var strong: Array = [_feature("queue", [change])]
	var pad: Array = [_feature("pad", [_edit("/C/U/B", "1", "4")])]
	var source: ServiceConflictSource = _source(model, {"mods:Sub|wins": [_item(PATH, "mods:Old", strong, null), _item(PATH, "mods:Mod", strong, pad, true)],
		"mods:Mod|loses": [_item(PATH, "mods:Sub", pad, strong, true)]})
	var names: Array = [source.layer_name("mods:Weak"), source.layer_name("mods:Mod")]
	var wins: Array[Dictionary] = source.entries("mods:Sub", "wins")
	var line: Dictionary = PatchWords.lines("wins", wins[0], "mods:Sub", source)[0]
	check_equal([line["what"], line["why"]], ["2 → 3", "queue beats tray of %s, pad of %s: the stronger mod wins" % names], "both are named")
	for lines: Array[Dictionary] in [PatchWords.lines("wins", wins[1], "mods:Sub", source),
			PatchWords.lines("loses", source.entries("mods:Mod", "loses")[0], "mods:Mod", source)]:
		check_equal(lines.map(func(row: Dictionary) -> Array: return [row["what"], row["why"]]),
			[["4 → 3", "queue beats pad of %s: the stronger mod wins" % names[1]]], "against one of them: its own value")
	check_equal(wins[1]["reason"], "queue beats pad: both set the same, the stronger mod wins", "why")
	_finish(model)


func test_long_lists_and_other_kinds_of_change() -> void:
	var edits: Array = []
	for number: int in 60:
		edits.append(_edit("/C/V%d" % number, "1", "2"))
	var entry: Dictionary = {"other": "mods:Mod", "patches": [_feature("many", edits, 300.0)]}
	var source: ConflictSource = ConflictSource.new()
	var lines: Array[Dictionary] = PatchWords.lines("wins", entry, "mods:Sub", source)
	check_equal([lines.size(), lines[PatchWords.MOST_LINES]["place"]], [PatchWords.MOST_LINES + 1, "260 more changes"], "a long list is cut and says so")
	var words: Array = []
	for edit: Dictionary in [_edit("/C", "", "<N>1</N>", null, "add"), _edit("/C/N", "<N>1</N>", "", null, "remove"),
			_edit("/C/N", "<N>1</N>", "<N>2</N>", null, "replace"), _edit("", "old", "new", null, "edit"),
			_edit("Score", "", "function Score() end", null, "append"), _edit("/C/Q", "", "1")]:
		words.append(PatchWords.place(edit) + "|" + PatchWords.what(edit))
	check_equal(words, ["added in C|<N>1</N>", "removed N|<N>1</N>", "replaced N|<N>1</N> → <N>2</N>", "text|old → new",
		"function Score|", "Q|(none) → 1"], "each kind in words")
	check_equal([PatchWords.short_address("/U/Ship[@Name='A/B[1]']/Speed"), PatchWords.short_address("/L/F[.=\"x.xml\"]"), PatchWords.short_address("/U/@k")],
		["Speed (A/B[1])", "F (x.xml)", "@k"], "the tag, and the name of what it is in")


func test_edit_as_patch_takes_a_patched_file_and_its_change_rows() -> void:
	var model: ManagerModel = _open([], true)
	var view: ConflictFilesView = _view(_clash(model), "mods:Sub")
	var asked: Array = []
	var opened: Array[String] = []
	view.patch_requested.connect(func(files: Array[Dictionary]) -> void: asked.append(files))
	view.open_requested.connect(func(path: String, _layer: String) -> void: opened.append(path))
	view.tree.get_root().get_child(0).select(0)
	check_equal(view.selected_files(), [{"path": PATH, "copy_id": PATH + "|mine", "size": 4.0, "patched": true}],
		"one file, the patched one, however many rows it has")
	view.patch.pressed.emit()
	check_equal(asked.size(), 1, "asked for once")
	view.tree.deselect_all()
	_files(view)[0].get_child(0).select(0)
	check_equal(view.selected_files().size(), 1, "a change stands for its file")
	view.activate_selected()
	check_equal(opened, [PATH], "and opens it")
	view.free()
	_finish(model)


func test_a_service_without_patched_files_shows_what_it_did() -> void:
	var model: ManagerModel = _open([], true)
	var item: Dictionary = _item(PATH, "mods:Mod", null, null)
	for field: String in ["patches", "other_patches", "partial"]:
		item.erase(field)
	item["identical"] = true
	var source: ServiceConflictSource = _source(model, {"mods:Sub|wins": [item]})
	var entry: Dictionary = source.entries("mods:Sub", "wins")[0]
	check_equal([entry["identical"], entry["reason"], PatchWords.lines("wins", entry, "mods:Sub", source).size()], [true, "", 0], "protocol 1.20")
	_finish(model)

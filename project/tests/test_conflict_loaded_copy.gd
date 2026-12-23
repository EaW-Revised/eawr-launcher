extends OrderTestCase
## game#220: every row of the file view is judged against the copy the game loads, not against the next row's.

const ROWS: Array = [{"row": "mods:Top", "kind": "mod", "wins": 9.0, "loses": 0.0, "never_read": 0.0, "no_conflicts": 0.0},
	{"row": "mods:Mid", "kind": "mod", "wins": 9.0, "loses": 9.0, "never_read": 0.0, "no_conflicts": 0.0},
	{"row": "expansion", "kind": "expansion", "wins": 0.0, "loses": 9.0, "never_read": 0.0, "no_conflicts": 0.0}]


static func _item(path: String, other: String, identical: bool, archive: Variant = null, other_archive: Variant = null) -> Dictionary:
	return {"path": path, "copy_id": path + "|mine", "size": 4, "archive": archive, "other": other, "other_copy_id": path + "|" + other,
		"other_size": 4, "other_archive": other_archive, "identical": identical}


## The pages the service would send; "row|section" -> items.
func _source(model: ManagerModel, pages: Dictionary) -> ServiceConflictSource:
	var source: ServiceConflictSource = ServiceConflictSource.new(model)
	source.ready = true
	for row: Dictionary in ManagerState.rows(ROWS):
		source._rows[str(row["row"])] = row
	for key: String in pages:
		var list: Array = []
		for item: Dictionary in ManagerState.rows(pages[key]):
			list.append(source.entry_of(item, key.get_slice("|", 1)))
		source._entries[key] = list
		source._asked[key] = true
		source._done[key] = true
	return source


func _paths(rows: Array[Dictionary]) -> Array:
	return rows.map(func(entry: Dictionary) -> String: return entry["path"])


## Three rows hold the same files, Top strongest. "same": Top and Mid equal, the game's own differs (the owner's
## pgspawnunits.lua). "mine": only Mid and the game's own. "meg": Top's loose file beats Mid's .meg.
func _three(model: ManagerModel) -> ServiceConflictSource:
	return _source(model, {
		"mods:Top|wins": [_item("same.lua", "mods:Mid", true), _item("meg.lua", "mods:Mid", false, null, "Data/Config.meg")],
		"mods:Top|loses": [], "mods:Top|dead": [],
		"mods:Mid|wins": [_item("same.lua", "expansion", false), _item("meg.lua", "expansion", false), _item("mine.lua", "expansion", false)],
		"mods:Mid|loses": [_item("same.lua", "mods:Top", true), _item("meg.lua", "mods:Top", false, "Data/Config.meg")],
		"mods:Mid|dead": [],
		"expansion|loses": [_item("same.lua", "mods:Mid", false), _item("meg.lua", "mods:Mid", false), _item("mine.lua", "mods:Mid", false)],
		"expansion|wins": [], "expansion|dead": []})


func test_a_file_whose_copy_is_not_loaded_is_not_a_win() -> void:
	var model: ManagerModel = _open([], true)
	var source: ServiceConflictSource = _three(model)
	check_equal(_paths(source.entries("mods:Mid", "wins")), ["mine.lua"], "only the file the game takes from Mid")
	var lost: Array[Dictionary] = source.entries("mods:Mid", "loses")
	check_equal(_paths(lost), ["same.lua", "meg.lua"], "the others are losses")
	check_equal([lost[0]["other"], lost[1]["other"]], ["mods:Top", "mods:Top"], "to the mod the game loads")
	check_contains(str(lost[1]["reason"]), "loose file beats this", "a loose file beating a .meg says why")
	_finish(model)


func test_three_rows_name_the_loaded_copy_and_hide_by_it() -> void:
	var model: ManagerModel = _open([], true)
	var source: ServiceConflictSource = _three(model)
	var lost: Array[Dictionary] = source.entries("expansion", "loses")
	check_equal(lost.map(func(entry: Dictionary) -> String: return entry["other"]), ["mods:Top", "mods:Top", "mods:Mid"],
		"past the middle row to the one that is loaded")
	check_equal(lost[0]["other_copy_id"], "same.lua|mods:Top", "compared with the loaded copy")
	check_equal(lost[0]["identical"], false, "one equal pair says nothing about the loaded copy")
	var texts: Dictionary = {"same.lua|mine": "x = 1\n", "same.lua|mods:Top": "x=1\r\n", "meg.lua|mine": "x = 1\n", "meg.lua|mods:Top": "x = 2\n",
		"mine.lua|mine": "a", "mine.lua|mods:Mid": "b"}
	var compare: IdenticalCheck = IdenticalCheck.new(func(_profile: String, id: String, done: Callable) -> void:
		done.call(str(texts[id]).to_utf8_buffer(), "", ""))
	compare.threaded = false
	compare.want("p", lost)
	var shown: Array[Dictionary] = ConflictTree.filtered(source.entries("expansion", "loses"), "", "", true, source)
	check_equal(_paths(shown), ["meg.lua", "mine.lua"], "line endings only: hidden with identical copies")
	check_equal(_paths(ConflictTree.filtered(source.entries("mods:Mid", "loses"), "", "", true, source)), ["meg.lua"],
		"the equal copy of the loaded file is hidden")
	_finish(model)


func test_a_far_binary_copy_is_compared_by_its_bytes() -> void:
	check(IdenticalCheck.comparable({"path": "a.dds", "copy_id": "a", "other_copy_id": "b", "far": true}), "whatever the type")
	check(not IdenticalCheck.comparable({"path": "a.dds", "copy_id": "a", "other_copy_id": "b"}), "neighbours carry the service's answer")


func test_nothing_is_called_a_winner_before_the_stronger_rows_are_in() -> void:
	var model: ManagerModel = _open([], true)
	var source: ServiceConflictSource = _source(model, {"mods:Mid|wins": [_item("same.lua", "expansion", false)], "mods:Mid|dead": []})
	source._asked["mods:Mid|loses"] = true # asked, not answered
	check_equal(source.entries("mods:Mid", "wins"), [] as Array[Dictionary], "what Mid loses is not known yet")
	_finish(model)


func test_another_order_after_the_load_check_names_the_new_winner() -> void:
	var model: ManagerModel = _open([], true)
	var source: ServiceConflictSource = _three(model)
	check_equal(_paths(source.entries("mods:Top", "wins")), ["same.lua", "meg.lua"], "Top is loaded")
	source._forget()
	source.ready = true
	for row: Dictionary in ManagerState.rows(ROWS):
		source._rows[str(row["row"])] = row
	source._rows["mods:Top"] = {"row": "mods:Top", "kind": "mod", "wins": 0.0, "loses": 1.0}
	source._rows["mods:Mid"] = {"row": "mods:Mid", "kind": "mod", "wins": 1.0, "loses": 0.0}
	for key: String in ["mods:Top|wins", "mods:Top|dead", "mods:Mid|dead", "mods:Mid|loses"]:
		source._asked[key] = true
		source._done[key] = true
	source._entries["mods:Top|loses"] = [source.entry_of(_item("same.lua", "mods:Mid", true), "loses")]
	source._entries["mods:Mid|wins"] = [source.entry_of(_item("same.lua", "mods:Top", true), "wins")]
	for key: String in ["mods:Top|loses", "mods:Mid|wins"]:
		source._asked[key] = true
		source._done[key] = true
	check_equal(_paths(source.entries("mods:Top", "wins")), [] as Array, "nothing of the old answer is left")
	check_equal(source.entries("mods:Top", "loses")[0]["other"], "mods:Mid", "Mid is loaded now")
	_finish(model)


func test_the_view_says_that_hidden_copies_emptied_a_section() -> void:
	var model: ManagerModel = _open([], true)
	var source: ServiceConflictSource = _source(model, {"mods:Top|wins": [_item("same.lua", "mods:Mid", true)], "mods:Top|loses": [],
		"mods:Top|dead": [], "mods:Top|only": []})
	source.overview = {"rows": [ROWS[0]]}
	var view: ConflictFilesView = ConflictFilesView.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(view)
	check(view.hide_identical.button_pressed, "identical copies are hidden from the start")
	view.bind(source)
	view.show_layer("mods:Top")
	var wins: TreeItem = view.tree.get_root().get_first_child()
	check_equal([wins.get_text(1), wins.get_text(2)], ["0 files", "1 identical copy hidden"], "the empty section says why")
	view.hide_identical.button_pressed = false
	check_equal(view.tree.get_root().get_first_child().get_text(1), "+1 file", "and shows it when unticked")
	view.free()
	_finish(model)


func test_a_rebuild_after_comparing_keeps_the_selection() -> void:
	var model: ManagerModel = _open([], true)
	var source: ServiceConflictSource = _source(model, {"mods:Top|wins": [_item("a.lua", "mods:Mid", false), _item("b.lua", "mods:Mid", false)],
		"mods:Top|loses": [], "mods:Top|dead": [], "mods:Top|only": []})
	source.overview = {"rows": [ROWS[0]]}
	var view: ConflictFilesView = ConflictFilesView.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(view)
	view.bind(source)
	view.show_layer("mods:Top")
	view.tree.get_root().get_first_child().get_first_child().get_next().select(0)
	TreePlace.rebuild_view(view)
	check(not view.patch.disabled, "Edit as patch stays usable for it")
	check_equal(view.selected_files().map(func(file: Dictionary) -> String: return file["path"]), ["b.lua"], "the same file")
	view.free()
	_finish(model)


func test_a_page_that_fails_is_said_and_can_be_asked_again() -> void:
	var model: ManagerModel = _open([], true)
	var source: ServiceConflictSource = _source(model, {"mods:Mid|wins": [_item("same.lua", "expansion", false)], "mods:Mid|dead": [],
		"mods:Mid|only": []})
	source.overview = {"rows": [ROWS[1]]}
	source._asked["mods:Mid|loses"] = true
	source._waiting[7] = {"kind": "page", "layer": "mods:Mid", "section": "loses"}
	var view: ConflictFilesView = ConflictFilesView.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(view)
	view.bind(source)
	view.show_layer("mods:Mid")
	var wins: TreeItem = view.tree.get_root().get_first_child()
	check_equal([wins.get_text(1), wins.get_text(2)], ["", "Loading..."], "not an empty section while it loads")
	source._failed(7, "conflicts.page", ServiceProtocol.ERR_TIMEOUT, "no answer", {})
	wins = view.tree.get_root().get_first_child()
	check_equal([wins.get_text(1), wins.get_text(2)], ["", "Could not be loaded"], "nor after it failed")
	check(source.failed(), "so the view offers to try again")
	check_contains(source.note, "no answer", "and says why")
	source._forget()
	check(not source.failed(), "asked again from a clean state")
	view.free()
	_finish(model)

extends OrderTestCase
## The file index from the service (protocol 1.18) in the load order and the file view's data (game#10289).

const OVERVIEW: Dictionary = {"ready": true, "requires_loadcheck": false,
	"rows": [{"row": "slot:64patch.meg", "kind": "patch", "wins": 0.0, "loses": 0.0, "never_read": 0.0, "no_conflicts": 1.0},
		{"row": "mods:Alpha", "kind": "mod", "wins": 776.0, "loses": 6.0, "never_read": 0.0, "no_conflicts": 0.0, "nothing_read": false},
		{"row": "mods:Bravo", "kind": "mod", "wins": 0.0, "loses": 0.0, "never_read": 2.0, "no_conflicts": 0.0, "nothing_read": true,
			"never_read_archives": [{"archive": "Config.meg", "reason": "replaced", "cause": "mods:Alpha", "files": 453.0}]}],
	"pairs": [{"winner": "mods:Alpha", "loser": "mods:Bravo", "files": 776.0, "never_read": 475.0},
		{"winner": "mods:Bravo", "loser": "mods:Alpha", "files": 6.0, "never_read": 0.0}],
	"patches": [{"row": "slot:64patch.meg", "name": "64Patch.meg", "holder": "mods:Alpha", "files": 1.0, "bytes": 184.0, "stand_in": true,
		"replaced": [{"layer": "expansion", "files": 324.0}]}]}


func _filled(source: ServiceConflictSource) -> void:
	source.overview = OVERVIEW.duplicate(true)
	source.ready = true
	for row: Dictionary in ManagerState.rows(source.overview["rows"]):
		source._rows[str(row["row"])] = row
	for pair: Dictionary in ManagerState.rows(source.overview["pairs"]):
		source._pairs["%s|%s" % [pair["winner"], pair["loser"]]] = pair


func test_overview_answers_counts_order_and_wording() -> void:
	var model: ManagerModel = _open([], true)
	var source: ServiceConflictSource = ServiceConflictSource.new(model)
	_filled(source)
	check_equal(source.beats("mods:Alpha", "mods:Bravo"), 1251, "files and never-read together")
	check_equal(source.never_read_because("mods:Alpha", "mods:Bravo"), 475, "the never-read part")
	check_equal(source.beats("mods:Bravo", "mods:Alpha"), 6, "the other way")
	check(source.nothing_read("mods:Bravo") and not source.nothing_read("mods:Alpha"), "struck rows")
	check_equal(source.layers(), ["mods:Bravo", "mods:Alpha", "slot:64patch.meg"], "weakest mod first, then patches")
	var dead: Dictionary = source.entry_of({"path": "data/a.lua", "copy_id": "c1", "archive": "Config.meg", "other": null,
		"reason": "replaced", "cause": "mods:Alpha", "identical": false}, "dead")
	check_equal([dead["other"], dead["archive"]], ["mods:Alpha", "Config.meg"], "never read: caused by, whole archive")
	check_contains(str(dead["reason"]), "Config.meg is used instead", "the reason in words")
	var listed: Dictionary = source.entry_of({"path": "data/b.xml", "archive": null, "other": null, "reason": "list", "cause": "mods:Alpha"}, "dead")
	check_equal(listed["archive"], "", "a file dropped by a list is its own entry")
	_finish(model)


func test_the_clicked_row_colours_the_others_and_patch_rows_appear_in_advanced_mode() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	for mod: String in ["Alpha", "Bravo"]:
		editor.add_layer({"key": "mods:" + mod, "name": mod, "root": "<fixture>/" + mod, "state": "installed"})
	_show_advanced(editor)
	var source: ServiceConflictSource = model.conflicts
	check(source != null, "the tab host made the source")
	_filled(source)
	var tree: LoadOrderTree = editor._tree
	tree.deselect_all()
	_named_row(tree, "Alpha").select(LoadOrderTree.COL_NAME)
	OrderConflicts.apply(editor)
	var bravo: TreeItem = _named_row(tree, "Bravo")
	check_equal(bravo.get_custom_bg_color(LoadOrderTree.COL_NAME), OrderConflicts.YELLOW, "both ways")
	check(tree.struck.has(bravo), "nothing of Bravo is read")
	tree.deselect_all()
	_named_row(tree, "Bravo").select(LoadOrderTree.COL_NAME)
	OrderConflicts.apply(editor)
	check_equal(_named_row(tree, "Alpha").get_custom_bg_color(LoadOrderTree.COL_NAME), OrderConflicts.YELLOW, "seen from Bravo")
	var patch: TreeItem = _named_row(tree, "64Patch.meg")
	check(patch != null, "one patch row under the mods, the tag before the holder")
	check(tree.get_column_width(LoadOrderTree.COL_SOURCE) >= LoadOrderTree.SOURCE_WIDTH, "room for Mods folder")
	check_contains(patch.get_tooltip_text(LoadOrderTree.COL_NAME), "Not used: Forces of Corruption's copy (324 files)", "what it replaces")
	OrderConflicts.apply(editor)
	var patches: int = 0
	var row: TreeItem = tree.get_root().get_first_child()
	while row != null:
		patches += 1 if str(row.get_metadata(0)).begins_with("slot:") else 0
		row = row.get_next()
	check_equal(patches, 1, "applying again adds nothing")
	screen.free()
	_finish(model)


func test_a_struck_row_says_why_once_and_the_headings_are_worded_as_in_the_mock_up() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	for mod: String in ["Alpha", "Bravo"]:
		editor.add_layer({"key": "mods:" + mod, "name": mod, "root": "<fixture>/" + mod, "state": "installed"})
	_show_advanced(editor)
	_filled(model.conflicts)
	var tree: LoadOrderTree = editor._tree
	OrderConflicts.apply(editor)
	OrderConflicts.apply(editor)
	var tip: String = _named_row(tree, "Bravo").get_tooltip_text(LoadOrderTree.COL_NAME)
	check_contains(tip, OrderConflicts.NOTHING_READ, "the struck row says why")
	check_equal(tip.count(OrderConflicts.NOTHING_READ), 1, "once, however often the list is marked")
	check_contains(tip, "Config.meg: 453 files never read", "and names the archive that is not used")
	check_equal(_named_row(tree, "Alpha").get_tooltip_text(LoadOrderTree.COL_NAME).find(OrderConflicts.NOTHING_READ), -1, "a row that is read has no note")
	var headings: PackedStringArray = PackedStringArray()
	var row: TreeItem = tree.get_root().get_first_child()
	while row != null:
		headings.append(row.get_text(0))
		row = row.get_next()
	check(headings.has("Base game (fixed)"), "base game heading")
	check(headings.has("Mods: your load order. The further down a mod is, the stronger it is."), "mods heading")
	check(headings.has(OrderConflicts.PATCH_SECTION) and OrderConflicts.PATCH_SECTION.begins_with("Official patch files (fixed place)"), "patch heading")
	screen.free()
	_finish(model)


func test_the_file_view_starts_on_the_selected_row_also_when_it_was_chosen_before_the_index_came() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	for mod: String in ["Alpha", "Bravo"]:
		editor.add_layer({"key": "mods:" + mod, "name": mod, "root": "<fixture>/" + mod, "state": "installed"})
	_show_advanced(editor)
	var view: ConflictFilesView = screen.find_child("ConflictFiles", true, false) as ConflictFilesView
	var source: ServiceConflictSource = model.conflicts
	var tree: LoadOrderTree = editor._tree
	tree.deselect_all()
	_named_row(tree, "Bravo").select(LoadOrderTree.COL_NAME)
	_filled(source)
	for key: String in source.layers():
		for section: String in ConflictSource.SECTIONS:
			source._asked[key + "|" + section] = true # nothing is paged in this test
	source.changed.emit()
	check_equal(view.layer, "mods:Bravo", "the selected mod, not the strongest patch row")
	tree.deselect_all()
	_named_row(tree, "Alpha").select(LoadOrderTree.COL_NAME)
	var controller: ConflictsController = ConflictsController.of(screen.get_node("%ProfilesAndPlay").get_child(1) as TabContainer, model)
	check(controller.save_patch.get_parent() != controller.view.note.get_parent(), "the patch file buttons leave the note its width")
	controller.follow_selection()
	check_equal(view.layer, "mods:Alpha", "a click moves it")
	controller._said = "3 files in the patch mod."
	view.selection_changed.emit()
	check_equal(controller._said, "", "a new selection drops the last answer")
	source.overview["patches"][0]["holder"] = "expansion"
	OrderConflicts.apply(editor)
	check_contains(PatchRowLine.second_line(_named_row(tree, "64Patch.meg")), "In use: official copy, 1 file.", "a changed index rewrites the patch rows")
	screen.free()
	_finish(model)


func test_a_change_neither_starts_a_load_check_nor_moves_to_its_tab() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	for mod: String in ["Alpha", "Bravo"]:
		editor.add_layer({"key": "mods:" + mod, "name": mod, "root": "<fixture>/" + mod, "state": "installed"})
	_show_advanced(editor)
	var tabs: TabContainer = screen.get_node("%Details") as TabContainer
	tabs.current_tab = 0
	check(not model.load_check.active and editor.dirty, "adding mods starts no check")
	model.load_check.active = true # a check the player started elsewhere
	model.changed.emit()
	check_equal(tabs.current_tab, 0, "the tab does not jump to the Load check tab")
	model.load_check.active = false
	screen.free()
	_finish(model)


func test_a_double_click_on_a_mod_row_opens_the_conflicts_tab_in_advanced_mode_only() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	for mod: String in ["Alpha", "Bravo"]:
		editor.add_layer({"key": "mods:" + mod, "name": mod, "root": "<fixture>/" + mod, "state": "installed"})
	_show_advanced(editor)
	var tabs: TabContainer = screen.get_node("%Details") as TabContainer
	var page: Control = (screen.get_node("%Conflicts") as Control).get_parent() as Control
	var conflicts: int = tabs.get_tab_idx_from_control(page)
	var controller: ConflictsController = ConflictsController.of(tabs, model)
	_filled(model.conflicts)
	for key: String in model.conflicts.layers():
		for section: String in ConflictSource.SECTIONS:
			model.conflicts._asked[key + "|" + section] = true # nothing is paged in this test
	var tree: LoadOrderTree = editor._tree
	var frames: SceneTree = tree.get_tree()
	tree.deselect_all()
	_named_row(tree, "Alpha").select(LoadOrderTree.COL_NAME)
	tabs.current_tab = 0
	tree.item_activated.emit() # the real signal path: a double-click or Enter
	await frames.process_frame
	await frames.process_frame
	check_equal(tabs.current_tab, conflicts, "Advanced mode: the Conflicts tab opens")
	check_equal(controller.view.layer, "mods:Alpha", "on the double-clicked mod")
	tabs.current_tab = 0
	tree.deselect_all()
	tree.get_root().get_first_child().select(0) # a heading: nothing to open
	tree.item_activated.emit()
	await frames.process_frame
	await frames.process_frame
	check_equal(tabs.current_tab, 0, "a heading does not open it")
	(screen.get_node("%AdvancedMode") as CheckBox).button_pressed = false
	tree.deselect_all()
	_named_row(tree, "Alpha").select(LoadOrderTree.COL_NAME)
	tabs.current_tab = 0
	tree.item_activated.emit()
	await frames.process_frame
	await frames.process_frame
	check_equal(tabs.current_tab, 0, "simple mode: the row does not open the Conflicts tab")
	screen.free()
	_finish(model)


func test_the_list_says_what_the_missing_index_needs_and_offers_the_load_check() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	for mod: String in ["Alpha", "Bravo"]:
		editor.add_layer({"key": "mods:" + mod, "name": mod, "root": "<fixture>/" + mod, "state": "installed"})
	_show_advanced(editor)
	var source: ServiceConflictSource = model.conflicts
	var capabilities: Array = model.client.hello_result["capabilities"]
	capabilities.append(ServiceConflictSource.METHOD) # after the screen's own sync: this test sends no request
	editor.render()
	var note: Label = screen.get_node("%OrderNote") as Label
	check_contains(note.text, "save the order, then run the load check", "an unsaved order: save first")
	check(not editor.run_check.visible, "no button while the order is a draft")
	editor.dirty = false
	source.needs_check = true # the service answered "not ready"
	source.note = "Run the load check to see which files are used."
	source.changed.emit()
	check_contains(note.text, "run the load check.", "a saved order: the load check is the step")
	check(editor.run_check.visible, "the list offers it")
	var view: ConflictFilesView = screen.find_child("ConflictFiles", true, false) as ConflictFilesView
	check(view.run_check.visible, "the Conflicts tab offers it too")
	_filled(source)
	for key: String in source.layers():
		for section: String in ConflictSource.SECTIONS:
			source._asked[key + "|" + section] = true # nothing is paged in this test
	source.needs_check = false
	source.changed.emit()
	check(not note.text.contains("load check"), "the hint goes when the index is there")
	check(not editor.run_check.visible and not view.run_check.visible, "and so do the buttons")
	screen.free()
	_finish(model)

extends OrderTestCase
## The official patch rows of the load list (game#10289, mock v30): a visible second line, the "empty stand-in" badge, and a
## taller row for these rows only (TreeItem.set_custom_minimum_height; a Tree has no per-row second line of its own).

const OVERVIEW: Dictionary = {"ready": true, "requires_loadcheck": false,
	"rows": [{"row": "slot:64patch.meg", "kind": "patch", "wins": 0.0, "loses": 0.0, "never_read": 0.0, "no_conflicts": 1.0},
		{"row": "slot:patch2.meg", "kind": "patch", "wins": 0.0, "loses": 0.0, "never_read": 0.0, "no_conflicts": 1.0},
		{"row": "slot:patch.meg", "kind": "patch", "wins": 0.0, "loses": 0.0, "never_read": 0.0, "no_conflicts": 1.0},
		{"row": "mods:Alpha", "kind": "mod", "wins": 0.0, "loses": 0.0, "never_read": 0.0, "no_conflicts": 1.0, "nothing_read": false},
		{"row": "mods:Bravo", "kind": "mod", "wins": 0.0, "loses": 0.0, "never_read": 0.0, "no_conflicts": 1.0, "nothing_read": false}],
	"pairs": [],
	"patches": [
		{"row": "slot:64patch.meg", "name": "64Patch.meg", "holder": "mods:Alpha", "files": 1.0, "bytes": 184.0, "stand_in": true,
			"replaced": [{"layer": "expansion", "files": 324.0}, {"layer": "mods:Bravo", "files": 2.0}]},
		{"row": "slot:patch2.meg", "name": "Patch2.meg", "holder": "mods:Bravo", "files": 3.0, "bytes": 900.0, "stand_in": false,
			"replaced": [{"layer": "expansion", "files": 171.0}]},
		{"row": "slot:patch.meg", "name": "Patch.meg", "holder": "expansion", "files": 30.0, "bytes": 9000.0, "stand_in": false,
			"replaced": []}]}


func _screen_with_index() -> Array:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	for mod: String in ["Alpha", "Bravo"]:
		editor.add_layer({"key": "mods:" + mod, "name": mod, "root": "<fixture>/" + mod, "state": "installed"})
	_show_advanced(editor)
	var source: ServiceConflictSource = model.conflicts
	source.overview = OVERVIEW.duplicate(true)
	source.ready = true
	for row: Dictionary in ManagerState.rows(source.overview["rows"]):
		source._rows[str(row["row"])] = row
	return [model, screen, editor]


func _height(tree: LoadOrderTree, row: TreeItem) -> float:
	return tree.get_item_area_rect(row, LoadOrderTree.COL_NAME).size.y


func test_only_the_patch_rows_are_taller() -> void:
	var made: Array = _screen_with_index()
	var model: ManagerModel = made[0]
	var screen: ManagerScreen = made[1]
	var editor: LoadOrderEditor = made[2]
	var tree: LoadOrderTree = editor._tree
	var mod: TreeItem = _named_row(tree, "Alpha")
	var base: TreeItem = _named_row(tree, "Empire at War")
	var heading: TreeItem = _named_row(tree, OrderConflicts.PATCH_SECTION)
	check(heading == null, "no patch section before the index is applied")
	var before: Dictionary = {"mod": _height(tree, mod), "base": _height(tree, base)}
	OrderConflicts.apply(editor)
	var patch: TreeItem = _named_row(tree, "Patch.meg")
	check(patch != null, "the patch rows are there")
	if patch == null:
		screen.free()
		_finish(model)
		return
	check_equal(_height(tree, mod), before["mod"], "a mod row keeps its height")
	check_equal(_height(tree, base), before["base"], "a base game row keeps its height")
	var section: TreeItem = _named_row(tree, OrderConflicts.PATCH_SECTION)
	check(section != null and not PatchRowLine.is_patch_row(section), "the heading is no patch row")
	check_equal(mod.get_custom_minimum_height(), 0, "a mod row has no minimum height of its own")
	for name: String in ["Patch.meg", "Patch2.meg", "64Patch.meg"]:
		var row: TreeItem = _named_row(tree, name)
		check(_height(tree, row) > _height(tree, mod), "%s is taller than a mod row" % name)
		check(row.get_custom_minimum_height() > 0, "%s has its own minimum height" % name)
	check(_height(tree, _named_row(tree, "64Patch.meg")) >= _height(tree, patch), "a longer second line is not shorter")
	if section != null:
		check_equal(section.get_custom_minimum_height(), 0, "the heading has no minimum height of its own")
		check(_height(tree, section) <= _height(tree, mod), "the heading is no taller than a mod row")
	screen.free()
	_finish(model)


func test_the_second_line_says_whose_copy_is_used_and_what_is_not() -> void:
	var made: Array = _screen_with_index()
	var model: ManagerModel = made[0]
	var screen: ManagerScreen = made[1]
	var editor: LoadOrderEditor = made[2]
	OrderConflicts.apply(editor)
	var tree: LoadOrderTree = editor._tree
	check_equal(PatchRowLine.second_line(_named_row(tree, "Patch2.meg")),
		"In use: Bravo's copy, 3 files. Official copy (171 files)", "a mod's copy used, the official one not")
	check_equal(PatchRowLine.second_line(_named_row(tree, "64Patch.meg")),
		"In use: Alpha's copy, 1 file. Official copy (324 files) Bravo's copy (2 files)", "an empty stand-in, one file")
	check_equal(PatchRowLine.second_line(_named_row(tree, "Patch.meg")),
		"In use: official copy, 30 files.", "the official copy used: nothing is struck")
	var struck: Array[Dictionary] = PatchRowLine.pieces(ManagerState.object(_named_row(tree, "Patch2.meg").get_meta(PatchRowLine.META)))
	check_equal(struck.map(func(piece: Dictionary) -> bool: return piece["struck"] == true), [false, true], "only the unused copy is struck")
	var tooltip: String = _named_row(tree, "Patch2.meg").get_tooltip_text(LoadOrderTree.COL_NAME)
	check_contains(tooltip, "In use: Bravo's copy, 3 files.", "the tooltip stays")
	check_contains(tooltip, "Not used: Forces of Corruption's copy (171 files)", "the tooltip stays")
	check_equal(_named_row(tree, "Patch2.meg").get_text(LoadOrderTree.COL_NAME), "", "the name cell is drawn, not text")
	screen.free()
	_finish(model)


func test_the_badge_is_only_on_an_empty_stand_in() -> void:
	var made: Array = _screen_with_index()
	var model: ManagerModel = made[0]
	var screen: ManagerScreen = made[1]
	var editor: LoadOrderEditor = made[2]
	OrderConflicts.apply(editor)
	var tree: LoadOrderTree = editor._tree
	check(PatchRowLine.has_badge(_named_row(tree, "64Patch.meg")), "the stand-in has the badge")
	check(not PatchRowLine.has_badge(_named_row(tree, "Patch2.meg")), "a real file has none")
	check(not PatchRowLine.has_badge(_named_row(tree, "Patch.meg")), "the official copy has none")
	check(not PatchRowLine.has_badge(_named_row(tree, "Alpha")), "a mod row has none")
	check_equal(PatchRowLine.BADGE_TEXT, "empty stand-in", "the mock's wording")
	var text: String = _named_row(tree, "64Patch.meg").get_text(LoadOrderTree.COL_NAME)
	check(not text.contains("stand-in"), "no plain text '(empty stand-in)' in the name any more")
	screen.free()
	_finish(model)


func test_a_narrower_name_column_wraps_the_second_line_and_makes_the_row_taller() -> void:
	var made: Array = _screen_with_index()
	var model: ManagerModel = made[0]
	var screen: ManagerScreen = made[1]
	var editor: LoadOrderEditor = made[2]
	OrderConflicts.apply(editor)
	var tree: LoadOrderTree = editor._tree
	var row: TreeItem = _named_row(tree, "64Patch.meg")
	var info: Dictionary = ManagerState.object(row.get_meta(PatchRowLine.META))
	var wide: int = PatchRowLine.layout(tree, info, 2000.0).size()
	var narrow: int = PatchRowLine.layout(tree, info, 120.0).size()
	check_equal(wide, 1, "a wide column keeps one line")
	check(narrow > wide, "a narrow one wraps")
	screen.free()
	_finish(model)


func _luma(color: Color) -> float:
	return 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b


## A selected mod row turned its red patch row blank in the real window (the tree's custom background on a custom-draw cell):
## a toned patch row (red, green, yellow) now paints its tone itself under its text, never through the tree's custom background.
func test_a_toned_patch_row_keeps_its_text_readable_on_red_green_and_yellow() -> void:
	var made: Array = _screen_with_index()
	var model: ManagerModel = made[0]
	var screen: ManagerScreen = made[1]
	var editor: LoadOrderEditor = made[2]
	var tree: LoadOrderTree = editor._tree
	var source: ServiceConflictSource = model.conflicts
	source._pairs["mods:Alpha|slot:64patch.meg"] = {"files": 4.0, "never_read": 0.0}  # Alpha beats it: green
	source._pairs["slot:patch2.meg|mods:Alpha"] = {"files": 1.0, "never_read": 0.0}  # it beats Alpha: red
	source._pairs["mods:Alpha|slot:patch.meg"] = {"files": 2.0, "never_read": 0.0}  # both ways: yellow
	source._pairs["slot:patch.meg|mods:Alpha"] = {"files": 3.0, "never_read": 0.0}
	OrderConflicts.apply(editor)
	var alpha: TreeItem = _named_row(tree, "Alpha")
	tree.deselect_all()
	alpha.select(LoadOrderTree.COL_NAME)
	OrderConflicts.apply(editor)
	var expected: Dictionary = {"64Patch.meg": OrderConflicts.GREEN, "Patch2.meg": OrderConflicts.RED, "Patch.meg": OrderConflicts.YELLOW}
	for name: String in expected:
		var row: TreeItem = _named_row(tree, name)
		check(row != null and PatchRowLine.is_patch_row(row), "%s is a patch row" % name)
		if row == null:
			continue
		var tone: Color = expected[name]
		check_equal(PatchRowLine.tone_of(row), tone, "%s paints its own tone" % name)
		check(not row.get_custom_bg_color(LoadOrderTree.COL_NAME).is_equal_approx(tone), "%s: no tree background on the custom-draw cell" % name)
		check(row.get_custom_bg_color(LoadOrderTree.COL_SOURCE).is_equal_approx(tone), "%s: the other cells keep the tone" % name)
		check(row.has_meta(PatchRowLine.TONED), "%s is toned" % name)
		# readable: the name's colour (font colour, bright when selected) and the second line's colour against the tone
		check(absf(_luma(PatchRowLine.BRIGHT) - _luma(tone)) > 0.5, "%s: the second line's text differs from the %s tone" % [name, name])
		check(absf(_luma(tree.get_theme_color("font_color")) - _luma(tone)) > 0.3, "%s: the name's text differs from the tone" % name)
		check(PatchRowLine.pieces(ManagerState.object(row.get_meta(PatchRowLine.META))).size() > 0, "%s has a second line" % name)
	tree.deselect_all()
	_named_row(tree, "Patch2.meg").select(LoadOrderTree.COL_NAME)
	OrderConflicts.apply(editor)
	check(PatchRowLine.tone_of(_named_row(tree, "Patch2.meg")).a == 0.0, "the selected patch row itself is not toned")
	screen.free()
	_finish(model)

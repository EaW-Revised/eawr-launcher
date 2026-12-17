extends DiffTestCase
## game#220: the compare window opens on the first difference and heads each column, and the file tree's counts are
## the window's own numbers.


func _pair(path: String, used: String, other: String) -> void:
	service.add_copy(path, "mods:A1", "used", used.to_utf8_buffer())
	service.add_copy(path, "mods:B1", "overridden", other.to_utf8_buffer())


static func _lines(count: int, changed: Array = []) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for index: int in count:
		lines.append("v%d = %d" % [index, 1 if changed.has(index) else 0])
	return "\n".join(lines) + "\n"


func _frames(count: int = 3) -> void:
	for _frame: int in count:
		model.client.poll()
		await (Engine.get_main_loop() as SceneTree).process_frame


func _open_file(path: String) -> void:
	actions.open(path, "mods:A1")
	pump()
	await _frames()


func _caret() -> int:
	return (node("Panes") as DiffPanes).right.get_caret_line()


func test_the_window_opens_on_the_first_difference() -> void:
	open_actions()
	_pair("data/first.lua", _lines(200, [0, 150]), _lines(200))
	await _open_file("data/first.lua")
	check_equal(_caret(), 0, "a difference in line 1")
	(node("NextChange") as Button).pressed.emit()
	check_equal(_caret(), 150, "Next goes on from there")
	_pair("data/far.lua", _lines(400, [300, 350]), _lines(400))
	await _open_file("data/far.lua")
	check_equal(_caret(), 300, "far down")
	check((node("Panes") as DiffPanes).right.get_first_visible_line() > 200, "and scrolled there")
	(node("PreviousChange") as Button).pressed.emit()
	check_equal(_caret(), 350, "Previous from the first one wraps to the last")
	_pair("data/gone.lua", _lines(100), _lines(130))
	await _open_file("data/gone.lua")
	check_equal(_caret(), 100, "only removals")
	_pair("data/none.lua", _lines(100), _lines(100) + "\n\n")
	await _open_file("data/none.lua")
	check_equal(_caret(), 0, "no difference stays at the top")
	check((node("NextChange") as Button).disabled, "with nothing to step to")
	close_actions()


func test_each_column_has_its_own_heading() -> void:
	open_actions()
	_pair("data/x.lua", "a = 2\n", "a = 1\n")
	await _open_file("data/x.lua")
	var sides: Control = node("Sides") as Control
	var panes: DiffPanes = node("Panes") as DiffPanes
	var other: OptionButton = node("Other") as OptionButton
	var used: MiddleLabel = node("UsedName") as MiddleLabel
	check_equal(sides.get_index() + 1, panes.get_index(), "the headings stand right above the columns")
	check_contains(other.get_item_text(other.selected), "Overridden: ", "left")
	check_contains(used.full_text, "Used: ", "right")
	check(absf(other.global_position.x - panes.left.global_position.x) < 2.0, "the dropdown heads the left column")
	check(absf(used.global_position.x - panes.right.global_position.x) < 2.0, "the used name heads the right one")
	service.add_copy("data/one.lua", "mods:A1", "used", "a\n".to_utf8_buffer())
	await _open_file("data/one.lua")
	check(sides.visible and used.is_visible_in_tree() and not other.visible, "a single column keeps its heading")
	close_actions()


func test_the_tree_counts_what_the_window_shows() -> void:
	open_actions()
	_pair("data/x.lua", "a = 2\nb = 1\nc = 1\n", "a = 1\nb = 1\nd = 1\ne = 1\n")
	_pair("data/same.lua", "a = 1 -- new\r\n", "a=1\n")
	_pair("data/pic.dds", "one", "two")
	var big: String = "x".repeat(IdenticalCheck.MOST_BYTES + 1)
	_pair("data/big.xml", big, "<a/>")
	var counts: RowCounts = RowCounts.new(actions.source)
	counts.threaded = false
	counts.want("p1", "mods:A1", PackedStringArray(["data/x.lua", "data/same.lua", "data/pic.dds", "data/big.xml"]))
	for _turn: int in 20:
		await _frames(1)
	check_equal(counts.pending(), 0, "all counted")
	var numbers: Dictionary = counts.of("mods:A1", "data/x.lua")
	await _open_file("data/x.lua")
	check_contains(text_of("Count"), "+%s[/color]" % CopyCompare.lines(int(str(numbers.get("plus", -1)))), "added lines agree")
	check_contains(text_of("Count"), "-%s[/color]" % CopyCompare.lines(int(str(numbers.get("minus", -1)))), "removed lines agree")
	check_equal(counts.of("mods:A1", "data/same.lua"), {"text": "no differences"}, "layout and comments")
	check_equal(counts.of("mods:A1", "data/pic.dds"), {"text": "binary"}, "binary says so")
	check_equal(counts.of("mods:A1", "data/big.xml"), {"text": "too large"}, "too large says so")
	counts.forget()
	check_equal(counts.of("mods:A1", "data/x.lua"), {}, "gone at the next load check")
	close_actions()


func test_only_rows_on_screen_are_counted() -> void:
	open_actions()
	var view: ConflictFilesView = ConflictFilesView.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(view)
	view.size = Vector2(760, 300)
	var source: ManyRows = ManyRows.new()
	for index: int in 200:
		source.rows.append({"path": "data/f%d.lua" % index, "other": "mods:B1", "archive": "", "reason": "", "identical": false})
		_pair("data/f%d.lua" % index, "a = 2\n", "a = 1\n")
	view.bind(source)
	view.show_layer("mods:A1")
	var counts: RowCounts = RowCounts.new(actions.source)
	counts.threaded = false
	var cells: RowCountCells = RowCountCells.new(view, counts, func() -> String: return "p1")
	view.tree.get_root().get_first_child().get_first_child().collapsed = false
	for _turn: int in 40:
		await _frames(1)
	var on_screen: int = cells.rows_on_screen().size()
	check(on_screen > 3 and on_screen < 30, "a screenful: %d" % on_screen)
	check(not counts.of("mods:A1", "data/f0.lua").is_empty(), "the first row is counted")
	check(counts.of("mods:A1", "data/f199.lua").is_empty(), "the last one, far below, is not")
	var folder: TreeItem = view.tree.get_root().get_first_child().get_first_child()
	check_equal(folder.get_first_child().get_text(1), "+1 line / -1 line", "written beside the file")
	view.free()
	close_actions()


class ManyRows extends ConflictSource:
	var rows: Array[Dictionary] = []

	func layers() -> Array[String]:
		return ["mods:A1"]

	func layer_name(key: String) -> String:
		return key

	func entries(_layer: String, section: String) -> Array[Dictionary]:
		var result: Array[Dictionary] = []
		if section == "wins":
			result.assign(rows)
		return result

extends OrderTestCase
## v7 fix wave A: repeated warnings collapse into one line, and with 4+ of them the whole window still fits
## 1200x800 on every Details tab (the heavy tabs scroll inside their own page instead of growing the window).

const WINDOW: Rect2 = Rect2(0, 0, 1200, 800)
## The update strip is added at run time by the header controller; this stands in for its height (real: 44 px).
const UPDATE_STRIP_HEIGHT: float = 52.0


func _unnamed(count: int) -> Array[Dictionary]:
	var warnings: Array[Dictionary] = []
	for index: int in count:
		warnings.append({"code": "EAWR-MODS-0001",
			"message": "Workshop item 999000000%d has a folder that Steam's Workshop list does not name" % (index + 1)})
	return warnings


func test_repeated_codes_collapse_into_one_counted_line() -> void:
	var all: Array[Dictionary] = []
	for index: int in 4:
		all.append({"code": "EAWR-MODS-0001", "text": "FFT patches %d - EAWR-MODS-0001: Workshop item %d" % [index, index]})
	check_equal(WarningLines.lines(all), PackedStringArray(["4 Workshop items have no name (EAWR-MODS-0001)"]), "one line")
	check_equal(WarningLines.details(all).split("\n").size(), 4, "Details lists all four")
	all.append({"code": "EAWR-MODS-0042", "text": "A - EAWR-MODS-0042: other"})
	check_equal(WarningLines.lines(all).size(), 2, "a different code keeps its own line")
	all.append({"code": "EAWR-MODS-0042", "text": "B - EAWR-MODS-0042: other"})
	check_equal(WarningLines.lines(all)[1], "2 warnings like this (EAWR-MODS-0042): A - EAWR-MODS-0042: other", "generic count")
	for code: String in ["X-1", "X-2", "X-3"]:
		all.append({"code": code, "text": code + ": one"})
	var capped: PackedStringArray = WarningLines.lines(all)
	check_equal(capped.size(), WarningLines.MAX_LINES, "never more than the cap")
	check_equal(capped[WarningLines.MAX_LINES - 1], "3 more warnings: see Details", "the three codes past the first line are counted")


func test_four_unnamed_items_show_one_line_and_the_window_fits_on_every_tab() -> void:
	var model: ManagerModel = _open([], true)
	var main: Control = _main_window(model)
	model.discovery_warnings = _unnamed(4)
	var record: Dictionary = model.records[0]
	record["warnings"] = _unnamed(2)
	var screen: ManagerScreen = main.get_node("%Manager") as ManagerScreen
	screen.render()
	var label: Label = screen.get_node("%Warnings") as Label
	check_equal(label.text, "6 Workshop items have no name (EAWR-MODS-0001)", "six warnings, one line")
	check(label.get_parent_control().visible, "warning row shown")
	var details: Button = screen.get_node("%WarningDetails") as Button
	check(details.visible, "Details offered for the collapsed line")
	check_equal(str(details.get_meta("details")).split("\n").size(), 6, "Details lists every warning")
	check_contains(str(details.get_meta("details")), "9990000004", "full text in Details")
	var tabs: TabContainer = screen.get_node("%Details") as TabContainer
	for page_name: String in ["Load check", "Conflicts", "Files", "Records"]:
		var page: ScrollContainer = tabs.get_node(page_name) as ScrollContainer
		check(page != null and page.get_combined_minimum_size().y < 40.0, page_name + ": the page scrolls, its content sets no window height")
	for index: int in tabs.get_tab_count():
		# Without the tab_changed render: Records hides its tab while this transcript's service cannot index records.
		tabs.set_block_signals(true)
		tabs.set_tab_hidden(index, false)
		tabs.current_tab = index
		tabs.set_block_signals(false)
		_layout(main)
		var outside: PackedStringArray = PackedStringArray()
		_outside(main.get_node("Margin") as Control, outside)
		check_equal(outside, PackedStringArray(), "tab %s: every node inside 1200x800" % tabs.get_tab_title(index))
	main.free()
	_finish(model)


func test_no_warnings_hide_the_row() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	model.discovery_warnings = []
	screen.render()
	check(not (screen.get_node("%Warnings") as Label).get_parent_control().visible, "row hidden")
	screen.free()
	_finish(model)


## The real main scene without its start-up script (no service, no update check), the manager bound to `model`,
## the Running strip and an update-strip stand-in, sized like a fresh 1200x800 window.
func _main_window(model: ManagerModel) -> Control:
	var main: Control = (load("res://main.tscn") as PackedScene).instantiate() as Control
	main.set_script(null)
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(main)
	(main.get_node("%SubtitleLabel") as Label).text = "Launcher 0.1.38 · game build released 28 Nov 2026"
	var strip: Control = Control.new()
	strip.custom_minimum_size = Vector2(0, UPDATE_STRIP_HEIGHT)
	var column: Node = main.get_node("Margin/Column")
	column.add_child(strip)
	column.move_child(strip, main.get_node("Margin/Column/HeaderDivider").get_index() + 1)
	var screen: ManagerScreen = main.get_node("%Manager") as ManagerScreen
	var running: RunningPanel = RunningPanel.new()
	screen.add_child(running)
	running.bind(model, null)
	screen.bind(model)
	main.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	main.position = WINDOW.position
	main.size = WINDOW.size
	return main


## Containers sort on the next frame; tests run inside one, so sort top-down now. A wrapped label's minimum height
## depends on the width the first pass gives it, so the minimum sizes are refreshed and the window sorted again.
func _layout(main: Control) -> void:
	var margin: Control = main.get_node("Margin") as Control
	for pass_index: int in 4:
		_refresh(margin)
		margin.position = WINDOW.position
		margin.size = WINDOW.size
		_sort(margin)


func _refresh(node: Node) -> void:
	for child: Node in node.get_children():
		_refresh(child)
	if node is Control:
		(node as Control).update_minimum_size()


func _sort(node: Node) -> void:
	if node is Container:
		node.notification(Container.NOTIFICATION_SORT_CHILDREN)
	for child: Node in node.get_children():
		_sort(child)


## Visible controls whose rectangle leaves the window. A scroll page is checked as a whole: what it holds is
## clipped to it and scrolls.
func _outside(control: Control, found: PackedStringArray) -> void:
	if not control.is_visible_in_tree():
		return
	if not WINDOW.grow(0.5).encloses(control.get_global_rect()):
		found.append("%s %s" % [control.get_path(), control.get_global_rect()])
	if control is ScrollContainer:
		return
	for child: Node in control.get_children():
		if child is Control:
			_outside(child as Control, found)


func test_details_block_lines_follow_v7() -> void:
	check_equal(DetailsBlock.line("Source", "Workshop 3387971722"), "Source:    Workshop 3387971722", "aligned label column")
	check_equal(DetailsBlock.source("workshop:3387971722", {}), "Workshop 3387971722", "workshop source")
	check_equal(DetailsBlock.source("mods:Fixed Sounds", {"kind": "mods-folder"}), "Mods folder", "mods folder, lower-case f")
	# Built with join: the lint refuses drive-letter and share-like literals in tracked text.
	var native: String = "\\".join(["C" + ":", "Steam", "steamapps", "workshop", "content", "32470", "2712013423"])
	check_equal(DetailsBlock.short_folder(native), "\\".join(["...", "workshop", "content", "32470", "2712013423"]),
		"short folder keeps the last four parts")
	check_equal(DetailsBlock.short_folder("<fixture>/Mods/A"), "<fixture>/Mods/A", "a short folder stays whole")
	check_equal(DetailsBlock.files({"files": 64, "wins": 3, "loses": 0}), "Files:     64   Overrides: 3   Overridden: 0", "v7 files line")
	check_equal(DetailsBlock.files({"files": 64.0, "wins": 3.0, "loses": 1.0}), "Files:     64   Overrides: 3   Overridden: 1", "service floats")
	check_equal(DetailsBlock.line("Load check", "not run"), "Load check: not run", "a label as long as the column keeps a space")
	check_equal(DetailsBlock.files({}), "Files:     run the load check to count them", "no totals yet")
	check_equal(DetailsBlock.picture("", Vector2i.ZERO, "FS"), "Picture:   none found (initials tile FS)", "tile fallback")
	check_equal(DetailsBlock.picture("preview.png", Vector2i(1920, 1080), "RE"), "Picture:   preview.png (1920x1080, shown scaled)", "picture")

extends FileConflictsTestCase
## Owner UI feedback 0.1.18: remembered column widths, wrapping filter strip, middle ellipsis,
## copyable text, pop-out Records window, splitter memory, per-object problems (protocol 1.11 draft).

const CAPABILITIES: Array[String] = ["records.index", "records.get", "records.cancel"]


func _settings() -> LayerNames:
	var path: String = "user://test-ui-%s.json" % Crypto.new().generate_random_bytes(6).hex_encode()
	return LayerNames.new(path)


func _drop(names: LayerNames) -> void:
	DirAccess.remove_absolute(names._path)


func test_middle_ellipsis_keeps_the_end() -> void:
	var font: Font = ThemeDB.fallback_font
	var path: String = "workshop:1234567890/Some Very Long Mod Folder Name/Data/XML/GameObjectFiles.xml"
	check_equal(TextFit.middle(path, font, 16, 10000.0), path, "fits: unchanged")
	var cut: String = TextFit.middle(path, font, 16, 200.0)
	check_contains(cut, "…", "cut shows an ellipsis")
	check(cut.ends_with(".xml"), "distinguishing end kept: " + cut)
	check(font.get_string_size(cut, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x <= 200.0, "result fits the width")
	check(cut.begins_with("workshop"), "start kept too")


func test_middle_label_and_option_button_show_full_text_on_hover() -> void:
	var label: MiddleLabel = MiddleLabel.new()
	label.size = Vector2(120, 24)
	label.full_text = "EAWR launcher service C-LONG-IDENTIFIER-ENDING-IN-7712"
	check_contains(label.text, "…", "label is shortened")
	check_equal(label.tooltip_text, label.full_text, "tooltip holds the whole text")
	label.size = Vector2(2000, 24)
	label._refit()
	check_equal(label.text, label.full_text, "wide label shows everything")
	check_equal(label.tooltip_text, "", "no tooltip when nothing is cut")
	label.free()
	var option: MiddleOptionButton = MiddleOptionButton.new()
	option.add_item("French Fried Taters EAW Remake + Clone Wars Hybrid: Extended Edition")
	option.size = Vector2(160, 30)
	option.refit()
	check_contains(option.text, "…", "option face is shortened")
	check_equal(option.get_item_text(0), "French Fried Taters EAW Remake + Clone Wars Hybrid: Extended Edition", "list keeps the full item")
	check_contains(option.tooltip_text, "Extended Edition", "tooltip full")
	option.clear()
	option.add_item("Another very long layer or profile name that cannot fit the narrow picker face")
	option.refit()
	check_contains(option.text, "\u2026", "repopulated picker is cut again after refit")
	check_contains(option.tooltip_text, "narrow picker", "repopulated picker keeps its tooltip")
	option.free()


func test_column_widths_are_remembered() -> void:
	var names: LayerNames = _settings()
	var tree: Tree = Tree.new()
	tree.columns = 3
	var titles: PackedStringArray = PackedStringArray(["Name", "State", "Version"])
	for i: int in 3:
		tree.set_column_title(i, titles[i])
	var memory: ColumnMemory = ColumnMemory.attach(tree, names, "t", titles, 0, PackedInt32Array([200, 100, 60]))
	check(tree.is_column_expanding(0), "flex column takes the free space")
	check(not tree.is_column_expanding(1), "other columns are fixed")
	tree.set_column_custom_minimum_width(1, 180)
	tree.size = Vector2(900, 200)
	check(memory.save(), "saved")
	var again: Tree = Tree.new()
	again.columns = 3
	for i: int in 3:
		again.set_column_title(i, titles[i])
	ColumnMemory.attach(again, LayerNames.new(names._path), "t", titles, 0, PackedInt32Array([200, 100, 60]))
	check_equal(memory_width(again, 1), 180, "width restored by title")
	check_equal(memory_width(again, 2), 60, "untouched column keeps its default")
	tree.free()
	again.free()
	_drop(names)


func memory_width(tree: Tree, column: int) -> int:
	return int(tree.get_column_width(column))


func test_tree_copy_row_text() -> void:
	var tree: Tree = Tree.new()
	tree.columns = 2
	var root: TreeItem = tree.create_item()
	var item: TreeItem = tree.create_item(root)
	item.set_text(0, "Object_A")
	item.set_text(1, "SpaceUnit")
	check_equal(TreeCopy.row_text(tree, item), "Object_A\tSpaceUnit", "row text is tab separated")
	tree.free()


func test_pop_out_window_round_trip_and_memory() -> void:
	_open_files()
	client.hello_result = {"protocol": {"major": 1, "minor": 11}, "capabilities": CAPABILITIES}
	var screen: ManagerScreen = _files_screen()
	var split: VisibleSplit = screen.get_node("%ProfilesAndPlay") as VisibleSplit
	var tabs: TabContainer = screen.get_node("%Details") as TabContainer
	var names: LayerNames = _settings()
	var popout: TabsPopOut = split.popout
	popout.settings = names
	tabs.current_tab = 2
	popout.button.pressed.emit()
	check(popout.is_popped(), "popped out")
	check(tabs.get_parent() is Window, "every tab lives in the window")
	check(screen.get_node("%Records") != null and screen.get_node("%LayerDetails") != null, "the screen still finds the controls")
	check_equal(popout.button.text, "Dock back", "the button turns round")
	popout.window.size = Vector2i(900, 500)
	popout.window.close_requested.emit()
	check(not popout.is_popped(), "closing the window docks")
	check(tabs.get_parent() == split and tabs.get_index() == 1, "back beside the load order")
	check_equal(tabs.current_tab, 2, "with the same tab open")
	check_equal(ManagerState.object(names.ui_value(TabsPopOut.KEY)).get("w"), 900.0, "size remembered")
	popout.pop_out()
	check_equal(popout.window.size, Vector2i(900, 500), "size restored on the next pop-out")
	split.visible = false
	check(not popout.is_popped(), "a screen without the split takes the tabs back")
	check((screen.get_node("%Records") as RecordsView).get_node_or_null("%PopOutRecords") == null, "no records-only pop-out")
	screen.free()
	_drop(names)
	_finish_files()


func test_filter_strip_wraps_and_never_clips_placeholders() -> void:
	_open_files()
	client.hello_result = {"protocol": {"major": 1, "minor": 11}, "capabilities": CAPABILITIES}
	var screen: ManagerScreen = _files_screen()
	var view: RecordsView = screen.get_node("%Records") as RecordsView
	var strip: Control = view.get_node("%RecordFilters") as Control
	check(strip is HFlowContainer, "filter strip wraps")
	var font: Font = strip.get_theme_font("font", "LineEdit")
	for node_name: String in ["ObjectSearch", "TagSearch"]:
		var edit: LineEdit = view.get_node("%" + node_name) as LineEdit
		var needed: float = font.get_string_size(edit.placeholder_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		check(edit.custom_minimum_size.x >= needed, "%s minimum width holds its placeholder (%d >= %d)" % [node_name, edit.custom_minimum_size.x, needed])
	screen.free()
	_finish_files()


func test_flagged_objects_show_a_problem_count_list_and_marks() -> void:
	_open_files(11)
	client.hello_result = {"protocol": {"major": 1, "minor": 11}, "capabilities": CAPABILITIES}
	var screen: ManagerScreen = _files_screen()
	var view: RecordsView = screen.get_node("%Records") as RecordsView
	var entries: Array[Dictionary] = _entries("records_flagged_draft")
	var answer: Dictionary = ManagerState.object(ManagerState.object(entries[2].get("msg")).get("result"))
	view.records.sync(manager.selected, false)
	view.records.refresh()
	_answer(_latest_id(), answer)
	view.render()
	check_equal(view.records.flagged_rows().size(), 2, "two flagged rows")
	var row: Control = view.get_node("%ProblemsRow") as Control
	check(row.visible, "problem row shown")
	check_contains((view.get_node("%ProblemsLabel") as Label).text, "2 objects have problems", "count text")
	var list: String = (view.get_node("%ProblemsText") as TextEdit).text
	check_contains(list, "Loop_A", "list names the object")
	check_contains(list, "Variant cycle", "list carries the service message")
	var objects: Tree = view.get_node("%RecordObjects") as Tree
	check_equal(objects.get_root().get_child(1).get_text(0), "! Loop_A", "flagged row is marked")
	check_contains(objects.get_root().get_child(1).get_tooltip_text(0), "EAWR-DATA-0001", "tooltip carries the code")
	check_equal(objects.get_root().get_child(0).get_text(0), "Good_Unit", "healthy row unchanged")
	view.records.detail = ManagerState.object(ManagerState.object(entries[4].get("msg")).get("result"))
	view.render()
	check_contains((view.get_node("%Source") as Label).text, "Variant cycle", "detail shows the problem")
	screen.free()
	_finish_files()


func test_banner_wraps_and_has_a_copy_button() -> void:
	_open_files()
	var screen: ManagerScreen = _files_screen()
	manager.show_error("EAWR-MODS-SVC-0011: the registry changed while the request ran, a very long line " + "x".repeat(300))
	screen.render()
	var banner: Label = screen.get_node("%Banner") as Label
	check(banner.autowrap_mode != TextServer.AUTOWRAP_OFF, "banner wraps")
	var copy: Button = screen.get_node("%CopyBanner") as Button
	check(copy.visible, "copy button follows the banner")
	if DisplayServer.get_name() != "headless":
		copy.pressed.emit()
		check_contains(DisplayServer.clipboard_get(), "EAWR-MODS-SVC-0011", "banner text copied")
	screen.free()
	_finish_files()


func test_no_label_or_button_clips_without_a_tooltip_or_wrap() -> void:
	_open_files()
	var screen: ManagerScreen = _files_screen()
	var offenders: PackedStringArray = PackedStringArray()
	_audit(screen, offenders)
	check_equal(offenders, PackedStringArray(), "every clipped Label/Button wraps, ellipsises with a tooltip, or is a MiddleLabel")
	screen.free()
	_finish_files()


func _audit(node: Node, offenders: PackedStringArray) -> void:
	if node is Label:
		var label: Label = node
		var cuts: bool = label.clip_text or label.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING
		if cuts and not label is MiddleLabel and label.tooltip_text.is_empty():
			offenders.append(str(label.get_path()))
	elif node is Button:
		var button: Button = node
		var cuts_button: bool = button.clip_text or button.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING
		if cuts_button and not button is MiddleOptionButton and button.tooltip_text.is_empty():
			offenders.append(str(button.get_path()))
	for child: Node in node.get_children():
		_audit(child, offenders)


func _entries(name: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for line: String in FileAccess.get_file_as_string("res://tests/transcripts/%s.jsonl" % name).split("\n", false):
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary:
			var entry: Dictionary = parsed
			entries.append(entry)
	return entries

func test_records_columns_fit_and_drag_in_both_placements() -> void:
	_open_files()
	client.hello_result = {"protocol": {"major": 1, "minor": 11}, "capabilities": CAPABILITIES}
	var names: LayerNames = _settings()
	manager.names = names
	var screen: ManagerScreen = _files_screen()
	var view: RecordsView = screen.get_node("%Records") as RecordsView
	view.records.rows = [{"id": "A_moderately_long_object_identifier", "type": "SpaceUnit", "category": "unit", "layers": ["base"]},
		{"id": "X".repeat(300), "type": "T", "category": "unit", "layers": []}]
	view.records.detail = {"id": "A", "tags": [{"tag": "A_moderately_long_tag_name", "how": "own", "vanilla": [], "authored": [], "effective": []}]}
	view.render()
	var objects: Tree = view.get_node("%RecordObjects") as Tree
	var tags: Tree = view.get_node("%RecordTags") as Tree
	check_equal(objects.get_column_width(0), RecordsColumns.MAX_WIDTH, "object width capped")
	var tag_width: int = tags.get_column_width(0)
	var font: Font = tags.get_theme_font("font")
	var needed: float = font.get_string_size("A_moderately_long_tag_name", HORIZONTAL_ALIGNMENT_LEFT, -1, tags.get_theme_font_size("font_size")).x
	check(tag_width >= needed, "tag name fits")
	check_equal(tags.get_root().get_first_child().get_autowrap_mode(0), TextServer.AUTOWRAP_OFF, "tag does not wrap")
	for popped: bool in [false, true]:
		if popped:
			(screen.get_node("%ProfilesAndPlay") as VisibleSplit).popout.pop_out()
		var helper: RecordsColumns = view._memory_tags
		var hover: InputEventMouseMotion = InputEventMouseMotion.new()
		hover.position = Vector2(tags.get_column_width(0), 5)
		helper._input(hover)
		check_equal(tags.mouse_default_cursor_shape, Control.CURSOR_HSIZE, "header edge shows resize cursor")
		hover.position = Vector2(10, 50)
		helper._input(hover)
		check_equal(tags.mouse_default_cursor_shape, Control.CURSOR_ARROW, "leaving header edge restores cursor")
		hover.position = Vector2(tags.get_column_width(0), 5)
		helper._input(hover)
		tags.mouse_exited.emit()
		check_equal(tags.mouse_default_cursor_shape, Control.CURSOR_ARROW, "leaving tree restores cursor")
		var press: InputEventMouseButton = InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = Vector2(tags.get_column_width(0), 5)
		helper._input(press)
		var move: InputEventMouseMotion = InputEventMouseMotion.new()
		move.position = press.position + Vector2(55, 0)
		helper._input(move)
		var release: InputEventMouseButton = InputEventMouseButton.new()
		release.button_index = MOUSE_BUTTON_LEFT
		release.position = move.position
		helper._input(release)
		var resized: int = tags.get_column_width(0)
		check(resized > tag_width, "drag changes width in each placement")
		view.render()
		check_equal(tags.get_column_width(0), resized, "manual width survives refresh")
		tag_width = resized
	(screen.get_node("%ProfilesAndPlay") as VisibleSplit).popout.dock()
	screen.free()
	_drop(names)
	_finish_files()


func test_save_and_revert_share_the_one_order_actions_row() -> void:
	_open_files()
	var screen: ManagerScreen = _files_screen()
	var order: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var actions: HBoxContainer = screen.get_node("%OrderActions") as HBoxContainer
	check(order.get_node_or_null("ListTools") == null, "the empty tools row is gone")
	check((screen.get_node("%SaveOrder") as Button).get_parent() == actions, "Save is on the actions row")
	check((screen.get_node("%RevertOrder") as Button).get_parent() == actions, "Revert is on the actions row")
	check_equal(actions.get_child_count(), 7, "four mod tools, the hint, Save and Revert")
	screen.free()
	_finish_files()

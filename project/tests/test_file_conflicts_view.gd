extends FileConflictsTestCase
## Controls, empty pages, sole providers and asynchronous UI state.


func test_filter_controls_send_combined_values_and_reset_cursor() -> void:
	_open_files()
	_sync_files()
	_answer(_latest_id(), _file_page(true, "next"))
	files.next_page()
	_answer(_latest_id(), _file_page())
	var screen: ManagerScreen = _files_screen()
	var view: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	var layer: OptionButton = view.get_node("%ConflictLayer") as OptionButton
	for index: int in layer.item_count:
		if str(layer.get_item_metadata(index)) == "base":
			layer.select(index)
	(view.get_node("%ConflictRole") as OptionButton).select(2)
	(view.get_node("%ConflictType") as LineEdit).text = "xml"
	(view.get_node("%ConflictPath") as LineEdit).text = "My Path"
	(view.get_node("%OnlyConflicts") as CheckBox).set_pressed_no_signal(false)
	(view.get_node("%HideIdentical") as CheckBox).set_pressed_no_signal(true)
	(view.get_node("%ApplyConflicts") as Button).pressed.emit()
	var params: Dictionary = transport.sent.back()["params"]
	check(not params.has("cursor"), "new filters restart cursor")
	check_equal(params.get("filters"), {"layer": "base", "role": "loser", "type": "xml", "path": "My Path",
		"conflicts_only": false, "hide_identical": true}, "all controls combined")
	check_equal(files.page, 0, "page reset")
	screen.free()
	_finish_files()


func test_empty_filtered_page_stays_ready_without_offering_load_check() -> void:
	_open_files()
	_sync_files()
	var empty: Dictionary = _file_page()
	empty["rows"] = []
	empty["total"] = 0
	_answer(_latest_id(), empty)
	var screen: ManagerScreen = _files_screen()
	var view: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	check_contains((view.get_node("%ConflictStatus") as Label).text, "0 matching paths", "empty result explanation")
	check(not (view.get_node("%ConflictsLoadCheck") as Button).visible, "empty is not unavailable")
	check((view.get_node("%NextConflicts") as Button).disabled, "no next page")
	check_equal((view.get_node("%ConflictRows") as Tree).get_root().get_child_count(), 0, "empty table")
	screen.free()
	_finish_files()


func test_sole_provider_null_hash_and_identical_flag_display_verbatim() -> void:
	_open_files()
	_sync_files()
	var result: Dictionary = _file_page()
	var sole: Dictionary = {"layer": "mods:Leaf", "origin": "loose", "source": "only.bin",
		"size": 1000, "sha256": null, "role": "only", "identical_to_winner": false}
	result["rows"] = [{"path": "data/only.bin", "winner": sole, "candidates": [sole], "identical": false},
		{"path": "data/same.bin", "winner": sole, "candidates": [sole], "identical": true}]
	_answer(_latest_id(), result)
	var screen: ManagerScreen = _files_screen()
	var view: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	var table: Tree = view.get_node("%ConflictRows") as Tree
	var row: TreeItem = table.get_root().get_first_child()
	row.select(0)
	table.item_selected.emit()
	check_contains((view.get_node("%ConflictDetails") as TextEdit).text, "not calculated for a sole provider", "no fabricated digest")
	check_equal(row.get_text(2), "", "sole provider has no losers")
	check_equal(row.get_next().get_text(3), "yes", "service identical flag, not launcher digest comparison")
	screen.free()
	_finish_files()


## The service's JSON numbers parse as floats; the detail text must not say "2048.0 bytes".
func test_candidate_size_is_a_whole_number() -> void:
	_open_files()
	_sync_files()
	var result: Dictionary = _file_page()
	var sole: Dictionary = {"layer": "mods:Leaf", "origin": "loose", "source": "only.bin",
		"size": 2048.0, "sha256": null, "role": "only", "identical_to_winner": false}
	result["rows"] = [{"path": "data/only.bin", "winner": sole, "candidates": [sole], "identical": false}]
	_answer(_latest_id(), result)
	var screen: ManagerScreen = _files_screen()
	var view: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	var table: Tree = view.get_node("%ConflictRows") as Tree
	table.get_root().get_first_child().select(0)
	table.item_selected.emit()
	var details: String = (view.get_node("%ConflictDetails") as TextEdit).text
	check_contains(details, "— 2048 bytes", "whole-number size")
	check(not details.contains("2048.0"), "no decimal size")
	screen.free()
	_finish_files()


func test_other_layers_precede_same_layer_copy_note() -> void:
	_open_files()
	_sync_files()
	var result: Dictionary = _file_page()
	var item: Dictionary = result["rows"][0]
	var own: Dictionary = {"layer": "mods:Leaf", "origin": "archive", "source": "own.meg",
		"size": 4, "sha256": "a".repeat(64), "role": "lose", "identical_to_winner": true}
	var candidates: Array[Dictionary] = ManagerState.rows(item.get("candidates"))
	candidates.insert(1, own)
	item["candidates"] = candidates
	_answer(_latest_id(), result)
	var screen: ManagerScreen = _files_screen()
	var view: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	var table: Tree = view.get_node("%ConflictRows") as Tree
	var row: TreeItem = table.get_root().get_first_child()
	check_contains(row.get_text(2), "fixture.meg; 1 copy from the same mod (see details)", "other layer before copy note")
	check_contains(row.get_tooltip_text(2), "own.meg", "tooltip retains same-layer source")
	row.select(0)
	table.item_selected.emit()
	check_contains((view.get_node("%ConflictDetails") as TextEdit).text, "own.meg", "details retain same-layer source")
	check_equal(row.get_text(3), "no", "identical remains service result")
	screen.free()
	_finish_files()


func test_disconnect_clears_rows_and_no_profile_has_no_request() -> void:
	_open_files()
	manager.selected = {}
	_sync_files()
	check_equal(transport.sent.size(), 1, "no selected profile means no request")
	manager.selected = _file_profile()
	_sync_files()
	_answer(_latest_id(), _file_page())
	client.shutdown()
	_sync_files()
	check(files.rows.is_empty() and files.layers.is_empty(), "disconnected results not presented as current")
	check_contains(files.note, "not connected", "disconnection explanation")
	_finish_files()


func test_unchanged_manager_renders_preserve_selection_and_candidate_details() -> void:
	_open_files()
	_sync_files()
	_answer(_latest_id(), _file_page())
	var screen: ManagerScreen = _files_screen()
	var view: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	var table: Tree = view.get_node("%ConflictRows") as Tree
	var row: TreeItem = table.get_root().get_first_child()
	row.select(0)
	table.item_selected.emit()
	var details: TextEdit = view.get_node("%ConflictDetails") as TextEdit
	var expected: String = details.text
	var changes: Array[bool] = []
	files.changed.connect(func() -> void: changes.append(true))
	for index: int in 5:
		manager.changed.emit()
	check(changes.is_empty(), "unchanged sync emits no signal")
	check(is_instance_valid(row), "same table item retained")
	check_equal(details.text, expected, "selected candidate text retained")
	check_equal(table.get_selected(), row, "selection retained")
	files.refresh()
	check(not changes.is_empty(), "real state transition still emits")
	screen.free()
	_finish_files()

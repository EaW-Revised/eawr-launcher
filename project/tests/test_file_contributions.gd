extends FileConflictsTestCase
## Contributions reuse file paging, with isolated state and service-supplied roles.


func _contributions() -> FileConflictsModel:
	var listing: FileConflictsModel = FileConflictsModel.new(client, gate, true)
	listing.settings_directory = files.settings_directory.path_join("contributions")
	manager.file_contributions = listing
	return listing


func _close_contributions() -> void:
	var directory: String = manager.file_contributions.settings_directory
	if DirAccess.dir_exists_absolute(directory):
		for file: String in DirAccess.get_files_at(directory):
			DirAccess.remove_absolute(directory.path_join(file))
		DirAccess.remove_absolute(directory)
	_finish_files()


func test_tab_starts_on_first_open_and_requests_selected_layer_all_roles() -> void:
	_open_files()
	var listing: FileConflictsModel = _contributions()
	var screen: ManagerScreen = _files_screen()
	check(not listing.pending, "hidden Files tab has no request")
	var before: int = transport.sent.size()
	(screen.get_node("%Details") as TabContainer).current_tab = 4
	check_equal(transport.sent.size(), before + 1, "opening Files starts one page request")
	check_equal(transport.sent.back()["method"], "files.page", "existing service method")
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("filters"), {
		"layer": "mods:Leaf", "role": "either", "type": "", "path": "", "conflicts_only": false,
		"hide_identical": false}, "list all contributions of saved layer")
	var view: FileConflictsView = screen.get_node("%Files") as FileConflictsView
	check(view.contributions and view.files == listing, "reused view binds independent model")
	check(not (view.get_node("%ConflictRole") as OptionButton).visible, "role stays either")
	check(not (view.get_node("%OnlyConflicts") as CheckBox).visible, "unique files included")
	screen.free()
	_close_contributions()


func test_win_lose_only_and_winning_source_are_service_rows() -> void:
	_open_files()
	var listing: FileConflictsModel = _contributions()
	var screen: ManagerScreen = _files_screen()
	(screen.get_node("%Details") as TabContainer).current_tab = 4
	var result: Dictionary = _file_page()
	var rows: Array[Dictionary] = ManagerState.rows(result["rows"])
	var winning: Dictionary = ManagerState.object(rows[0]["winner"])
	var lower: Dictionary = ManagerState.rows(rows[0]["candidates"])[1].duplicate(true)
	var leaf_loser: Dictionary = winning.duplicate(true)
	leaf_loser["role"] = "lose"
	lower["role"] = "win"
	var sole: Dictionary = winning.duplicate(true)
	sole["role"] = "only"
	sole["sha256"] = null
	rows.append({"path": "data/overridden.xml", "winner": lower, "candidates": [lower, leaf_loser], "identical": false})
	rows.append({"path": "data/only.bin", "winner": sole, "candidates": [sole], "identical": false})
	result["rows"] = rows
	_answer(_latest_id(), result)
	var view: FileConflictsView = screen.get_node("%Files") as FileConflictsView
	var table: Tree = view.get_node("%ConflictRows") as Tree
	var first: TreeItem = table.get_root().get_first_child()
	check_equal(first.get_text(1), "win", "winning role verbatim")
	check_equal(first.get_next().get_text(1), "lose", "losing role verbatim")
	check_contains(first.get_next().get_text(2), "Empire at War", "supplied winner named when layer loses")
	check_contains(first.get_next().get_text(2), "fixture.meg", "winner source supplied by service")
	check_equal(first.get_next().get_next().get_text(1), "only", "sole provider role verbatim")
	check_equal(first.get_next().get_next().get_text(2), "", "only has no overriding winner")
	first.get_next().get_next().select(0)
	table.item_selected.emit()
	check_contains((view.get_node("%ConflictDetails") as TextEdit).text, "not calculated for a sole provider", "unique hash remains absent")
	check(listing.ready, "reused model accepted page")
	screen.free()
	_close_contributions()


func test_paging_requests_and_replies_are_independent_from_conflicts() -> void:
	_open_files()
	var listing: FileConflictsModel = _contributions()
	_sync_files()
	var conflicts_id: int = _latest_id()
	listing.sync(manager.selected, false, false)
	var files_id: int = _latest_id()
	_answer(conflicts_id, _file_page(true, "conflicts-next", "conflicts"))
	check(listing.pending and listing.rows.is_empty(), "other model response cannot populate Files")
	_answer(files_id, _file_page(true, "files-next", "layer-files"))
	check_equal(str(files.rows[0]["path"]), "conflicts", "Files response cannot replace Conflicts")
	listing.next_page()
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("cursor"), "files-next", "Files cursor forwarded unchanged")
	_answer(_latest_id(), _file_page(true, null, "page-two"))
	check_equal(listing.page, 1, "Files advanced")
	check_equal(files.page, 0, "Conflicts page unchanged")
	listing.previous_page()
	check(not ManagerState.object(transport.sent.back()["params"]).has("cursor"), "previous returns to first page")
	_close_contributions()


func test_layer_and_path_controls_keep_either_role_and_include_unique_files() -> void:
	_open_files()
	var listing: FileConflictsModel = _contributions()
	var screen: ManagerScreen = _files_screen()
	(screen.get_node("%Details") as TabContainer).current_tab = 4
	_answer(_latest_id(), _file_page(true, "next"))
	var view: FileConflictsView = screen.get_node("%Files") as FileConflictsView
	var layer: OptionButton = view.get_node("%ConflictLayer") as OptionButton
	for index: int in layer.item_count:
		check(not str(layer.get_item_metadata(index)).is_empty(), "Files requires a chosen layer")
		if str(layer.get_item_metadata(index)) == "base":
			layer.select(index)
	(view.get_node("%ConflictPath") as LineEdit).text = "my/path"
	(view.get_node("%ConflictType") as LineEdit).text = ".XML"
	(view.get_node("%ApplyConflicts") as Button).pressed.emit()
	check_equal(listing.filters, {"layer": "base", "role": "either", "type": ".XML", "path": "my/path",
		"conflicts_only": false, "hide_identical": false}, "combined contribution filters")
	check(not ManagerState.object(transport.sent.back()["params"]).has("cursor"), "layer change resets cursor")
	screen.free()
	_close_contributions()


func test_dirty_busy_and_profile_changes_discard_abandoned_pages() -> void:
	_open_files()
	var listing: FileConflictsModel = _contributions()
	listing.sync(manager.selected, false, false)
	var abandoned: int = _latest_id()
	listing.sync(manager.selected, false, true)
	_answer(abandoned, _file_page())
	check(listing.rows.is_empty() and not listing.can_query(), "dirty draft rejects old response")
	check_contains(listing.note, "Save or revert", "draft explanation")
	listing.sync(manager.selected, false, false)
	var old_profile: int = _latest_id()
	manager.selected = _file_profile("second")
	listing.sync(manager.selected, true, false)
	_answer(old_profile, _file_page())
	check(listing.rows.is_empty() and not listing.can_query(), "busy profile switch rejects old page")
	listing.sync(manager.selected, false, false)
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("profile"), "second", "fresh selected profile requested")
	_close_contributions()


func test_old_service_disables_files_with_update_note_and_no_request() -> void:
	_open_files(3)
	var listing: FileConflictsModel = _contributions()
	var screen: ManagerScreen = _files_screen()
	(screen.get_node("%Details") as TabContainer).current_tab = 4
	check_equal(transport.sent.size(), 1, "old service receives hello only")
	check_contains(listing.note, "Update the game", "old service explanation")
	check_contains(listing.note, "layer files", "Files note names this view")
	var view: FileConflictsView = screen.get_node("%Files") as FileConflictsView
	check((view.get_node("%ApplyConflicts") as Button).disabled, "unsupported filters disabled")
	screen.free()
	_close_contributions()


func test_missing_capability_sends_no_file_requests() -> void:
	_open_files(5, false)
	var listing: FileConflictsModel = _contributions()
	listing.sync(manager.selected, false, false)
	check_equal(transport.sent.size(), 1, "missing capability sends no file query")
	check_contains(listing.note, "Update the game", "missing capability explained")
	_close_contributions()


func test_missing_index_offers_existing_load_check_action() -> void:
	_open_files()
	var listing: FileConflictsModel = _contributions()
	var screen: ManagerScreen = _files_screen()
	(screen.get_node("%Details") as TabContainer).current_tab = 4
	_answer(_latest_id(), _file_page(false))
	check_contains(listing.note, "Run the load check", "missing index explained")
	var view: FileConflictsView = screen.get_node("%Files") as FileConflictsView
	check((view.get_node("%ConflictsLoadCheck") as Button).visible, "load check action offered")
	(view.get_node("%ConflictsLoadCheck") as Button).pressed.emit()
	check(gate.active and not listing.can_query(), "existing load check action blocks file queries")
	screen.free()
	_close_contributions()


func test_contribution_filters_persist_separately_and_force_safe_mode() -> void:
	_open_files()
	var listing: FileConflictsModel = _contributions()
	_sync_files()
	_answer(_latest_id(), _file_page())
	listing.sync(manager.selected, false, false)
	_answer(_latest_id(), _file_page())
	listing.apply_filters({"layer": "base", "role": "loser", "conflicts_only": true, "hide_identical": true, "path": "saved"})
	check_equal(listing.filters["role"], "either", "contributions cannot become losers-only")
	check_equal(listing.filters["conflicts_only"], false, "unique files cannot be excluded")
	check_equal(files.filters, FileConflictsModel.defaults(), "Conflicts filters unchanged")
	var restored: FileConflictsModel = FileConflictsModel.new(client, gate, true)
	restored.settings_directory = listing.settings_directory
	restored.sync(manager.selected, false, false)
	check_equal(restored.filters, listing.filters, "independent sidecar restores contribution filters")
	_close_contributions()

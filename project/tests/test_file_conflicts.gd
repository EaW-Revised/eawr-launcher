extends FileConflictsTestCase
## File pages are service results, including all filter semantics and precedence.


func test_old_service_requires_game_update_and_preserves_client_minimum() -> void:
	_open_files(3)
	_sync_files()
	check_equal(transport.sent.size(), 1, "no unsupported page request")
	check_contains(files.note, "Update the game", "older service explanation")
	check_equal(client.state, ModsServiceClient.State.READY, "other manager operations remain available")
	check_equal(ManagerState.object(ManagerState.object(transport.sent[0]["params"]).get("protocol")).get("min_minor"), 1.0, "client floor unchanged")
	var screen: ManagerScreen = _files_screen()
	var view: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	check_contains((view.get_node("%ConflictStatus") as Label).text, "Update the game", "tab explains version")
	check((view.get_node("%ApplyConflicts") as Button).disabled, "unsupported controls disabled")
	screen.free()
	_finish_files()


func test_missing_capability_is_unavailable_even_with_minor_four() -> void:
	_open_files(4, false)
	_sync_files()
	check(not files.available(), "capability is required")
	check_equal(transport.sent.size(), 1, "no request")
	_finish_files()


func test_first_page_filters_and_opaque_forward_backward_paging() -> void:
	_open_files()
	_sync_files()
	check_equal(transport.sent.back()["method"], "files.page", "first request")
	var params: Dictionary = transport.sent.back()["params"]
	check_equal(params.get("filters"), FileConflictsModel.defaults(), "all filter defaults sent")
	check_equal(params.get("limit"), 100.0, "bounded page")
	_answer(_latest_id(), _file_page(true, "opaque-next"))
	check(files.ready and not files.pending, "first page accepted")
	check_equal(files.total, 201, "service total")
	files.next_page()
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("cursor"), "opaque-next", "cursor not parsed")
	_answer(_latest_id(), _file_page(true, null, "data/xml/second.xml"))
	check_equal(files.page, 1, "second page")
	files.previous_page()
	check(not ManagerState.object(transport.sent.back()["params"]).has("cursor"), "first page uses no cursor")
	_answer(_latest_id(), _file_page(true, "opaque-next"))
	check_equal(files.page, 0, "back to first")
	_finish_files()


func test_all_combined_filters_are_forwarded_and_persist_per_profile() -> void:
	_open_files()
	_sync_files()
	_answer(_latest_id(), _file_page())
	var combined: Dictionary = {"layer": "base", "role": "loser", "type": ".XML", "path": "SHARED",
		"conflicts_only": true, "hide_identical": true}
	files.apply_filters(combined)
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("filters"), combined, "AND filters preserved, not computed")
	_answer(_latest_id(), _file_page())
	manager.selected = _file_profile("other")
	_sync_files()
	check_equal(files.filters, FileConflictsModel.defaults(), "new profile has own defaults")
	_answer(_latest_id(), _file_page())
	manager.selected = _file_profile()
	_sync_files()
	check_equal(files.filters, combined, "profile filters restored from sidecar")
	var restarted: FileConflictsModel = FileConflictsModel.new(client, gate)
	restarted.settings_directory = files.settings_directory
	restarted.sync(_file_profile(), true, false)
	check_equal(restarted.filters, combined, "survives model restart")
	_finish_files()


func test_profile_and_filter_changes_ignore_late_pages() -> void:
	_open_files()
	_sync_files()
	var abandoned: int = _latest_id()
	manager.selected = _file_profile("other")
	_sync_files()
	var current: int = _latest_id()
	_answer(abandoned, _file_page(true, "old-cursor"))
	check(files.pending and files.rows.is_empty(), "previous profile cannot replace current rows")
	files.apply_filters({"path": "new"})
	var filtered: int = _latest_id()
	_answer(current, _file_page(true, "other-old"))
	check(files.pending and files.rows.is_empty(), "previous filters cannot replace current rows")
	_answer(filtered, _file_page(true, null, "new"))
	check_equal(str(files.rows[0]["path"]), "new", "current response accepted")
	_finish_files()


func test_load_check_blocks_pages_and_refreshes_after_completion() -> void:
	_open_files()
	_sync_files()
	var abandoned: int = _latest_id()
	gate.run()
	_sync_files()
	var count: int = transport.sent.size()
	files.refresh()
	files.apply_filters({"path": "during check"})
	check_equal(transport.sent.size(), count, "no file request during check")
	_answer(abandoned, _file_page())
	check(files.rows.is_empty(), "old page ignored while load check runs")
	var run: int = _latest_id()
	_answer(run, {"report": _report()})
	_sync_files()
	check_equal(transport.sent.back()["method"], "files.page", "completion triggers new page")
	_answer(_latest_id(), _file_page())
	check(files.ready, "fresh cache visible")
	_finish_files()


func test_unsaved_order_blocks_requests_and_clears_flags() -> void:
	_open_files()
	_sync_files()
	_answer(_latest_id(), _file_page())
	var count: int = transport.sent.size()
	_sync_files(false, true)
	files.refresh()
	check_equal(transport.sent.size(), count, "draft cannot query saved chain")
	check(files.layers.is_empty(), "saved totals not shown on a draft")
	check_contains(files.note, "Save or revert", "actionable draft status")
	_sync_files()
	check_equal(transport.sent.size(), count + 1, "saved or reverted chain refreshes")
	_finish_files()


func test_stale_cursor_restarts_once_and_second_error_does_not_poison_manager() -> void:
	_open_files()
	_sync_files()
	_answer(_latest_id(), _file_page(true, "stale"))
	files.next_page()
	var failed: int = _latest_id()
	var count: int = transport.sent.size()
	transport.replies.append(JSON.stringify({"id": failed, "error": {"code": "EAWR-MODS-SVC-0005", "message": "stale cursor"}}))
	client.poll()
	check_equal(transport.sent.size(), count + 1, "one automatic restart")
	check(not ManagerState.object(transport.sent.back()["params"]).has("cursor"), "restart at page one")
	transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {"code": "EAWR-MODS-SVC-0005", "message": "rejected again"}}))
	client.poll()
	_sync_files()
	check_equal(transport.sent.size(), count + 1, "second rejection cannot loop")
	check_contains(files.note, "rejected again", "second service error retained")
	check_contains(files.note, "Refresh", "explicit recovery")
	check(manager.banner.is_empty() and not manager.busy, "informational failure does not alter profile flow")
	files.refresh()
	check(not ManagerState.object(transport.sent.back()["params"]).has("cursor"), "refresh restarts paging")
	_finish_files()


func test_repeated_cursor_and_page_bound_are_not_unbounded() -> void:
	_open_files()
	_sync_files()
	_answer(_latest_id(), _file_page(true, "repeat"))
	files.next_page()
	_answer(_latest_id(), _file_page(true, "repeat"))
	check(files.next_cursor.is_empty(), "repeated cursor rejected")
	check_contains(files.note, "repeated", "cursor error explained")
	files.page = FileConflictsModel.MAX_PAGES - 1
	files.next_cursor = "more"
	var count: int = transport.sent.size()
	files.next_page()
	check_equal(transport.sent.size(), count, "bounded cursor history")
	_finish_files()


func test_ready_false_run_button_starts_check_without_extra_file_request() -> void:
	_open_files()
	_sync_files()
	_answer(_latest_id(), _file_page(false))
	var screen: ManagerScreen = _files_screen()
	var view: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	var run: Button = view.get_node("%ConflictsLoadCheck") as Button
	check(run.visible and not run.disabled, "load check offered")
	check_contains((view.get_node("%ConflictStatus") as Label).text, "Run the load check", "missing cache explanation")
	run.pressed.emit()
	check_equal(transport.sent.back()["method"], "loadcheck.start", "existing load check action")
	check(gate.active, "check runs")
	check((view.get_node("%ApplyConflicts") as Button).disabled, "filters disabled during check")
	screen.free()
	_finish_files()


func test_table_details_and_layer_flags_use_service_totals() -> void:
	_open_files()
	_sync_files()
	_answer(_latest_id(), _file_page())
	var screen: ManagerScreen = _files_screen()
	var view: FileConflictsView = screen.get_node("%Conflicts") as FileConflictsView
	var table: Tree = view.get_node("%ConflictRows") as Tree
	var row: TreeItem = table.get_root().get_first_child()
	check_equal(row.get_text(0), "data/xml/shared.xml", "path shown verbatim")
	check_contains(row.get_text(1), "synthetic-leaf", "winner source")
	check_contains(row.get_text(2), "fixture.meg", "losing archive source")
	row.select(0)
	table.item_selected.emit()
	check_contains((view.get_node("%ConflictDetails") as TextEdit).text, "b".repeat(64), "loser digest from service")
	var layers: Tree = screen.get_node("%Layers") as Tree
	var layer: TreeItem = ManagerTestCase._layer_row(layers, 0)
	check_contains(layer.get_tooltip_text(LoadOrderTree.COL_NAME), "+12", "wins flag count")
	check_contains(layer.get_tooltip_text(LoadOrderTree.COL_NAME), "−3", "loses flag count")
	check_contains(layer.get_tooltip_text(LoadOrderTree.COL_NAME), "Only: 5", "service total tooltip")
	check_contains(ManagerTestCase._named_row(layers, "Empire at War").get_tooltip_text(LoadOrderTree.COL_SOURCE), "−12", "base layer flags")
	screen.free()
	_finish_files()


func test_synthetic_protocol_four_transcripts_replay_strictly() -> void:
	for name: String in ["files_page_ready", "files_page_requires_loadcheck"]:
		var replay: ReplayTransport = ReplayTransport.from_file("res://tests/transcripts/" + name + ".jsonl")
		check(replay.is_draft, "presentation fixtures explicitly marked synthetic draft")
		var replay_client: ModsServiceClient = ModsServiceClient.new(1)
		check(replay_client.start(replay), "replay opens")
		replay_client.poll()
		var replay_gate: LoadCheckModel = LoadCheckModel.new(replay_client)
		var replay_files: FileConflictsModel = FileConflictsModel.new(replay_client, replay_gate)
		replay_files.settings_directory = "user://test-conflict-replay-" + name
		replay_files.sync(_file_profile(), false, false)
		replay_client.poll()
		check_equal(replay_files.ready, name == "files_page_ready", "recorded readiness")
		check_equal(replay_files.requires_loadcheck, name != "files_page_ready", "recorded rebuild state")
		replay_client.shutdown()
		check(replay.is_finished() and replay.last_error().is_empty(), "strict outgoing parameters: " + replay.last_error())

extends WorkshopWatchTestCase

func test_published_catalog_refreshes_all_profile_status_pages_and_keeps_draft() -> void:
	_open_watch()
	var capabilities: Array = client.hello_result["capabilities"]
	capabilities.append("mods.startup")
	manager.profiles = [{"id": "fixture", "name": "fixture", "status": "ok"},
		{"id": "other", "name": "other", "status": "ok"}]
	var screen: ManagerScreen = ManagerTestCase._screen(manager)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor._selected = 0
	editor.step(-1)
	var draft: Dictionary = editor.draft.duplicate(true)
	var selected: Dictionary = manager.selected.duplicate(true)
	_baseline()
	for status: String in ["missing", "ok"]:
		watch.tick(3.0, true)
		_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true, "startup_update": true})
		_answer(_latest_id(), {"records": [_record("workshop:77"), _record("workshop:88")], "warnings": [], "next_cursor": null})
		check_equal(transport.sent.back()["method"], "profile.list", "refresh the whole profile list")
		_answer(_latest_id(), {"profiles": [{"id": "fixture", "name": "fixture", "status": status}], "next_cursor": "page-two"})
		check_equal(ManagerState.object(transport.sent.back()["params"]).get("cursor"), "page-two", "forward profile cursor")
		_answer(_latest_id(), {"profiles": [{"id": "other", "name": "other", "status": status}], "next_cursor": null})
		_answer(_latest_id(), {"profile": selected.duplicate(true), "status": status, "rows": []})
		_answer(_latest_id(), {"launchable": status == "ok", "diagnostics": [], "edges": [], "rows": []})
		check_equal(manager.profiles[1].get("status"), status, "selected list status refreshed")
		check_equal(manager.profiles[2].get("status"), status, "unselected list status refreshed")
		check_equal(manager.selected, selected, "selection retained")
		check_equal(editor.draft, draft, "unsaved order retained")
		check(editor.dirty, "dirty state retained")
	screen.free()
	_finish_watch()

func test_published_startup_catalog_replaces_rows_atomically() -> void:
	_open_watch()
	var capabilities: Array = client.hello_result["capabilities"]
	capabilities.append("mods.startup")
	_baseline()
	var before: Array[Dictionary] = manager.records.duplicate(true)
	watch.tick(3.0, true)
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true, "startup_update": true})
	check_equal(transport.sent.back()["method"], "mods.startup", "fetch the published complete catalog")
	check_equal(manager.records, before, "old complete rows remain until publication")
	_discovered()
	check_equal(manager.records.size(), 3, "published rows arrive")
	_finish_watch()


func test_failed_startup_catalog_fetch_retries_after_service_acknowledged_it() -> void:
	_open_watch()
	var capabilities: Array = client.hello_result["capabilities"]
	capabilities.append("mods.startup")
	_baseline()
	watch.tick(3.0, true)
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true, "startup_update": true})
	transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {"code": "EAWR-MODS-SVC-0005", "message": "stale cursor"}}))
	client.poll()
	check(not manager.busy, "failure leaves the previous rows usable")
	watch.tick(3.0, true)
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true})
	check_equal(transport.sent.back()["method"], "mods.startup", "retry published snapshot even without another service flag")
	_discovered()
	check_equal(manager.records.size(), 3, "retry eventually publishes")
	_finish_watch()


func test_older_service_or_missing_capability_keeps_manual_refresh() -> void:
	_open_watch(4)
	watch.tick(30.0, true)
	check_equal(transport.sent.size(), 1, "old service never polled")
	check(manager.banner.is_empty(), "no unsupported error")
	check(manager.can_request_play(), "other operations remain usable")
	_finish_watch()


func test_minor_five_without_capability_does_not_poll() -> void:
	_open_watch(5, false)
	watch.tick(30.0, true)
	check_equal(transport.sent.size(), 1, "capability required")
	_finish_watch()


func test_poll_interval_visibility_busy_and_single_outstanding_request() -> void:
	_open_watch()
	_baseline()
	var count: int = transport.sent.size()
	watch.tick(2.9, true)
	check_equal(transport.sent.size(), count, "at least three seconds")
	watch.tick(0.2, true)
	check_equal(transport.sent.back()["method"], "mods.changes", "metadata only")
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("previous"), "a".repeat(64), "opaque revision")
	watch.tick(30.0, true)
	check_equal(transport.sent.size(), count + 1, "one pending request")
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true})
	watch.tick(30.0, false)
	watch.tick(2.9, true)
	check_equal(transport.sent.size(), count + 1, "hidden window resets interval")
	manager.busy = true
	watch.tick(3.0, true)
	check_equal(transport.sent.size(), count + 1, "busy manager does not poll")
	manager.busy = false
	watch.tick(0.0, true)
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true})
	_finish_watch()


func test_incomplete_snapshot_keeps_last_rows_revision_and_banner() -> void:
	_open_watch()
	_baseline()
	manager.banner = "Existing message"
	var before: Array[Dictionary] = manager.records.duplicate(true)
	watch.tick(3.0, true)
	_answer(_latest_id(), {"revision": "", "changed": false, "complete": false})
	check_equal(watch.revision, "a".repeat(64), "last complete revision")
	check_equal(manager.records, before, "last rows retained")
	check_equal(manager.banner, "Existing message", "no new error")
	check(not manager.busy, "no refresh started")
	_finish_watch()


func test_new_item_refreshes_once_preserves_profile_unsaved_order_and_selection() -> void:
	_open_watch()
	var screen: ManagerScreen = ManagerTestCase._screen(manager)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor._selected = 0
	editor.step(-1)
	check(editor.dirty, "unsaved order created")
	var draft: Dictionary = editor.draft.duplicate(true)
	var selected: Dictionary = manager.selected.duplicate(true)
	var index: int = editor._selected
	_baseline()
	_change()
	check_equal(transport.sent.back()["method"], "mods.discover", "one discovery refresh")
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("walk_trees"), false, "no asset tree walk")
	watch.tick(30.0, true)
	_discovered()
	check_equal(manager.records.size(), 3, "new item available automatically")
	check_equal(manager.selected, selected, "saved profile selection unchanged")
	check_equal(editor.draft, draft, "unsaved order unchanged")
	check(editor.dirty, "dirty state retained")
	check_equal(editor._selected, index, "selected layer retained")
	check_equal(watch.revision, "b".repeat(64), "commit revision only after refresh")
	var discoveries: int = 0
	for message: Dictionary in transport.sent:
		if message.get("method") == "mods.discover":
			discoveries += 1
	check_equal(discoveries, 1, "no discovery on unchanged baseline or each poll")
	screen.free()
	_finish_watch()


func test_downloading_blocks_play_and_clears_after_steam_finishes() -> void:
	_open_watch()
	_baseline()
	_change()
	_discovered("downloading")
	check(not manager.can_request_play(), "Play disabled while downloading")
	manager.order_check.unchecked = true
	check(not manager.can_request_play(), "unchecked order cannot bypass download")
	var launches: Array[bool] = []
	manager.play_requested.connect(func(_profile: Dictionary, _root: String) -> void: launches.append(true))
	manager._load_check_finished(true)
	check(launches.is_empty(), "late confirmation cannot launch")
	check_contains(manager.banner, "Steam is downloading", "clear refusal")
	_change("c")
	_discovered()
	check(manager.can_request_play(), "automatic refresh restores Play")
	_finish_watch()


func test_update_label_is_usable_and_download_label_uses_fresh_records() -> void:
	_open_watch()
	manager.records[0]["state"] = "needs-update"
	check(manager.can_request_play(), "available update is not an active download")
	var screen: ManagerScreen = ManagerTestCase._screen(manager)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	check_contains(ManagerTestCase._layer_row(editor._tree, 0).get_tooltip_text(LoadOrderTree.COL_NAME), "Steam lists an update", "Steam update label")
	manager.records[0]["state"] = "downloading"
	manager.changed.emit()
	check_contains(ManagerTestCase._layer_row(editor._tree, 0).get_tooltip_text(LoadOrderTree.COL_NAME), "Steam is downloading", "fresh state overrides old profile rows")
	check_contains((screen.get_node("%Banner") as Label).text, "Wait for Steam", "disabled Play explained")
	screen.free()
	_finish_watch()


func test_background_failure_keeps_rows_and_retries_same_revision() -> void:
	_open_watch()
	_baseline()
	var records: Array[Dictionary] = manager.records.duplicate(true)
	_change()
	transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {"code": "EAWR-MODS-SVC-0005", "message": "stale cursor"}}))
	client.poll()
	check(not manager.busy, "background failure releases busy")
	check_equal(manager.records, records, "partial rows not published")
	check(manager.banner.is_empty(), "background error is silent")
	check_equal(watch.revision, "a".repeat(64), "change remains pending for retry")
	watch.tick(3.0, true)
	_answer(_latest_id(), {"revision": "b".repeat(64), "changed": false, "complete": false})
	_finish_watch()


func test_discovery_pages_are_atomic_and_do_not_reload_profile_selection() -> void:
	_open_watch()
	_baseline()
	var before: Array[Dictionary] = manager.records.duplicate(true)
	_change()
	_answer(_latest_id(), {"records": [_record("workshop:77", "needs-update")], "warnings": [], "next_cursor": "opaque-next"})
	check_equal(manager.records, before, "no partial row replacement")
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("cursor"), "opaque-next", "service cursor forwarded")
	_answer(_latest_id(), {"records": [_record("workshop:88")], "warnings": [], "next_cursor": null})
	_answer(_latest_id(), {"profile": manager.selected.duplicate(true), "status": "ok", "rows": []})
	_answer(_latest_id(), {"launchable": true, "diagnostics": [], "rows": [], "edges": []})
	check_equal(manager.records[0].get("state"), "needs-update", "all pages published")
	check_equal(watch.revision, "b".repeat(64), "revision committed")
	_finish_watch()


func test_repeated_cursor_abandons_partial_refresh_without_error() -> void:
	_open_watch()
	_baseline()
	_change()
	var page: Dictionary = {"records": [_record("workshop:99")], "warnings": [], "next_cursor": "repeated"}
	_answer(_latest_id(), page)
	_answer(_latest_id(), page)
	check(not manager.busy, "bad cursor cannot loop")
	check_equal(manager.records.size(), 2, "last complete catalog retained")
	check_equal(watch.revision, "a".repeat(64), "change remains unconsumed")
	check(manager.banner.is_empty(), "no automatic refresh error")
	_finish_watch()


func test_change_answer_during_another_operation_waits_for_idle_poll() -> void:
	_open_watch()
	_baseline()
	watch.tick(3.0, true)
	manager.busy = true
	_answer(_latest_id(), {"revision": "b".repeat(64), "changed": true, "complete": true})
	check_equal(transport.sent.back()["method"], "mods.changes", "another operation not interrupted")
	check_equal(watch.revision, "a".repeat(64), "change not lost")
	manager.busy = false
	_change()
	_discovered()
	_finish_watch()


func test_startup_baseline_precedes_discovery_and_catches_change_during_initial_scan() -> void:
	_open_watch()
	manager.loaded = false
	manager.busy = true
	watch.prime()
	check_equal(transport.sent.back()["method"], "mods.changes", "baseline can precede initial discovery")
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true})
	# The initial discovery finishes with old rows while Steam completes a new item.
	manager.loaded = true
	manager.busy = false
	_change()
	_discovered()
	check_equal(manager.records.size(), 3, "first following poll catches the new item")
	_finish_watch()


func test_transient_acf_keeps_old_rows_and_revision_with_note_only_after_three_polls() -> void:
	_open_watch()
	_baseline()
	manager.records[0]["state"] = "downloading"
	var before: Array[Dictionary] = manager.records.duplicate(true)
	for attempt: int in 3:
		_change()
		_answer(_latest_id(), {"records": [_record("workshop:77")], "next_cursor": null,
			"warnings": [{"code": "EAWR-MODS-0002", "message": "Synthetic unreadable Workshop list"}]})
		check_equal(manager.records, before, "malformed ACF does not replace downloading with installed")
		check_equal(watch.revision, "a".repeat(64), "next poll retries the same unconsumed revision")
		check(not manager.can_request_play(), "download cannot bypass through a partial Steam write")
		if attempt < 2:
			check(manager.banner.is_empty(), "transient malformed write is silent")
	check_contains(manager.banner, "Synthetic unreadable Workshop list", "persistent failure has the usual note")
	_change()
	_discovered()
	check(manager.banner.is_empty(), "recovery clears only the automatic error")
	check(manager.can_request_play(), "complete recovery restores Play")
	_finish_watch()


func test_vanished_draft_layer_remains_missing_with_visible_notice() -> void:
	_open_watch()
	manager.records.append(_record("workshop:99"))
	var screen: ManagerScreen = ManagerTestCase._screen(manager)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(_record("workshop:99"))
	var draft: Dictionary = editor.draft.duplicate(true)
	_baseline()
	_change()
	_answer(_latest_id(), {"records": [_record("workshop:77"), _record("workshop:88")], "warnings": [], "next_cursor": null})
	_answer(_latest_id(), {"profile": manager.selected.duplicate(true), "status": "ok", "rows": manager.layer_rows.duplicate(true)})
	check(manager.busy and not manager.can_request_play(), "saved-chain check still pending")
	_answer(_latest_id(), {"launchable": true, "diagnostics": [], "rows": [], "edges": []})
	check_equal(editor.draft, draft, "vanished layer is not silently removed")
	check(editor.dirty, "unsaved order retained")
	check_contains(ManagerTestCase._layer_row(editor._tree, 2).get_tooltip_text(LoadOrderTree.COL_NAME), "missing", "vanished row has a definite missing state")
	check_contains(ManagerTestCase._layer_row(editor._tree, 2).get_text(LoadOrderTree.COL_NAME), "⚠", "missing layer is marked in the list")
	check_contains((editor.get_node("%OrderNote") as Label).text, ManagerTestCase._layer_row(editor._tree, 2).get_text(LoadOrderTree.COL_NAME).trim_suffix(" ⚠") + " is no longer installed", "visible notice names the vanished item")
	screen.render()
	check_contains(ManagerTestCase._layer_row(editor._tree, 2).get_tooltip_text(LoadOrderTree.COL_NAME), "missing", "missing state survives later renders")
	screen.free()
	_finish_watch()


func test_automatic_chain_download_message_clears_when_steam_finishes() -> void:
	_open_watch()
	manager.selected["order_source"] = "metadata"
	_baseline()
	_change()
	_answer(_latest_id(), {"records": [_record("workshop:77", "downloading"), _record("workshop:88")], "warnings": [], "next_cursor": null})
	_answer(_latest_id(), {"profile": manager.selected.duplicate(true), "status": "missing", "rows": [_record("workshop:77", "downloading")]})
	check_equal(transport.sent.back()["method"], "chain.resolve", "automatic profile uses service resolution")
	_answer(_latest_id(), {"launchable": false, "diagnostics": [{"code": "EAWR-MODS-0010", "key": "workshop:77", "message": "Steam has not finished this layer"}]})
	check_contains(manager.banner, "Steam has not finished", "automatic failure visible")
	_change("c")
	_discovered()
	check(manager.banner.is_empty(), "successful automatic validation clears its prior download error")
	check(manager.can_request_play(), "automatic profile can Play after Steam finishes")
	# A later user message must not be confused with the last background validation note.
	manager.banner = "Unrelated user error"
	_change("d")
	_discovered()
	check_equal(manager.banner, "Unrelated user error", "unrelated error preserved")
	_change("e")
	_discovered()
	check_equal(manager.banner, "Unrelated user error", "unchanged user error never becomes watcher-owned")
	_finish_watch()

extends WorkshopWatchTestCase
## Issue 134 (from the #127/#130 review): the background refresh drops a Manual row the Workshop also lists, a
## rediscover asked for while a mods.changes poll runs waits for it, and a dropped rediscover leaves no stale message.

const VOICE: String = "synthetic-voice"


static func _manual(root: String) -> Dictionary:
	return {"key": "path:1", "name": root, "kind": "manual", "root": root, "state": "installed", "role": "unknown",
		"fingerprint": {"time_updated": 0}}


## Answers the background discovery (one page), the profile reload and the saved-chain check.
func _rediscovered(found: Array[Dictionary]) -> void:
	check_equal(transport.sent.back()["method"], "mods.discover", "background discovery sent")
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("walk_trees"), false, "no asset tree walk")
	_answer(_latest_id(), {"records": found, "warnings": [], "next_cursor": null})
	_answer(_latest_id(), {"profile": manager.selected.duplicate(true), "status": "ok", "rows": manager.layer_rows.duplicate(true)})
	_answer(_latest_id(), {"launchable": true, "diagnostics": [], "edges": [], "rows": []})


func _fail_latest() -> void:
	transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {"code": "EAWR-MODS-SVC-0005", "message": "synthetic failure"}}))
	client.poll()


## A Manual record whose folder the Workshop also lists, as the background refresh (not full discovery) returns it.
func test_background_refresh_keeps_one_row_for_a_folder_the_workshop_also_lists() -> void:
	_open_watch()
	_baseline()
	_change()
	var workshop: Dictionary = _record("workshop:99")
	workshop["root"] = "synthetic-99"
	_rediscovered([_record("workshop:77"), _record("workshop:88"), _manual("synthetic-99/"), workshop])
	var keys: Array[String] = []
	for record: Dictionary in manager.records:
		keys.append(str(record.get("key", "")))
	check_equal(keys, ["workshop:77", "workshop:88", "workshop:99"], "the Workshop row wins, one row per folder")
	check(not manager.busy, "refresh finished")
	_finish_watch()


func test_rediscover_waits_for_the_running_poll_then_starts() -> void:
	_open_watch()
	_baseline()
	watch.tick(3.0, true)
	check_equal(transport.sent.back()["method"], "mods.changes", "a poll is running")
	var sent: int = transport.sent.size()
	check(watch.rediscover(), "accepted")
	check(watch.rediscovering(), "queued counts as rediscovering")
	check_equal(transport.sent.size(), sent, "nothing sent while the poll runs")
	check(not manager.busy, "queued, not started")
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true})
	check(manager.busy, "an unchanged poll still starts the queued refresh")
	_rediscovered([_record("workshop:77"), _record("workshop:88"), _manual(VOICE)])
	check(not watch.rediscovering(), "done")
	check(not ManualFolders.record_for(manager.records, VOICE).is_empty(), "the new folder is listed")
	check_equal(watch.revision, "a".repeat(64), "revision kept")
	_finish_watch()


func test_queued_rediscover_survives_a_busy_poll_answer_and_adds_the_folder() -> void:
	_open_watch()
	var screen: ManagerScreen = ManagerTestCase._screen(manager)
	var controller: ManualFolderController = screen.get_node("ManualFolders") as ManualFolderController
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	_baseline()
	watch.tick(3.0, true)
	controller.pending = VOICE
	controller._refresh_started = true
	check(watch.rediscover(), "queued behind the poll")
	manager.busy = true # for example the player picked another profile meanwhile
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true})
	check(watch.rediscovering(), "still queued while the manager is busy")
	manager.busy = false
	manager.changed.emit()
	check(manager.problem.is_empty(), "no message against the old records: " + manager.problem)
	check_equal(controller.pending, VOICE, "the folder still waits")
	watch.tick(3.0, true)
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true})
	_rediscovered([_record("workshop:77"), _record("workshop:88"), _manual(VOICE)])
	check(controller.pending.is_empty(), "resolved")
	var keys: Array[String] = []
	for layer: Dictionary in ManagerState.rows(editor.draft.get("layers")):
		keys.append(str(layer.get("key", "")))
	check(keys.has("path:1"), "the folder joins the order: %s" % [keys])
	check(manager.problem.is_empty(), "no problem shown: " + manager.problem)
	screen.free()
	_finish_watch()


func test_dropped_rediscover_leaves_no_stale_message() -> void:
	_open_watch()
	var screen: ManagerScreen = ManagerTestCase._screen(manager)
	var controller: ManualFolderController = screen.get_node("ManualFolders") as ManualFolderController
	var dropped: Array[int] = [0]
	watch.refresh_dropped.connect(func() -> void: dropped[0] += 1)
	_baseline()
	watch.tick(3.0, true)
	controller.pending = VOICE
	controller._refresh_started = true
	check(watch.rediscover(), "queued behind the poll")
	_fail_latest()
	check_equal(dropped[0], 1, "the dropped refresh is reported")
	check(not watch.rediscovering(), "nothing queued any more")
	check(controller.pending.is_empty(), "the picked folder no longer waits")
	manager.changed.emit()
	check(manager.problem.is_empty(), "no 'did not list' message: " + manager.problem)
	check_equal(ManualFolders.record_for(manager.records, VOICE), {}, "old records unchanged")
	# A started refresh that fails is dropped the same way.
	controller.pending = VOICE
	controller._refresh_started = true
	check(watch.rediscover(), "starts at once with no poll running")
	check(manager.busy, "refresh running")
	_fail_latest()
	check_equal(dropped[0], 2, "reported again")
	check(not manager.busy and controller.pending.is_empty(), "busy released, folder no longer waits")
	check(manager.problem.is_empty(), "still no message: " + manager.problem)
	screen.free()
	_finish_watch()


func test_unrelated_dropped_refresh_preserves_folder_waiting_for_confirmation() -> void:
	_open_watch()
	var screen: ManagerScreen = ManagerTestCase._screen(manager)
	var controller: ManualFolderController = screen.get_node("ManualFolders") as ManualFolderController
	_baseline()
	_change()
	controller.pending = VOICE
	controller._refresh_started = false
	_fail_latest()
	check_equal(controller.pending, VOICE, "unrelated failure does not clear the pending folder")
	screen.free()
	_finish_watch()


func test_rediscover_works_without_changes_capability() -> void:
	_open_watch(4, false)
	check(not watch.available(), "polling is unavailable on the older service")
	check(watch.rediscover(), "manual rediscovery still starts")
	_rediscovered([_record("workshop:77"), _record("workshop:88"), _manual(VOICE)])
	check(not ManualFolders.record_for(manager.records, VOICE).is_empty(), "the folder is published")
	_finish_watch()

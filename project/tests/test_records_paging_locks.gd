extends FileConflictsTestCase
## Protocol 1.11 tag paging and 1.12 profile locks; synthetic answers, no game data.


func _open_records(minor: int = 12) -> RecordsModel:
	_open_files(12)
	client.hello_result = {"protocol": {"major": 1, "minor": minor},
		"capabilities": ["records.index", "records.get", "records.cancel", "profile.locks", "profile.save", "profile.delete", "profile.list"]}
	var records: RecordsModel = RecordsModel.new(client)
	records.sync(manager.selected, false)
	return records


func _tag(name: String, too_large: bool = false) -> Dictionary:
	var tag: Dictionary = {"tag": name, "how": "own", "vanilla": [], "authored": [], "effective": []}
	if too_large:
		tag["too_large"] = true
	return tag


func test_truncated_detail_fetches_every_slice_with_tag_offset() -> void:
	var records: RecordsModel = _open_records()
	records.select_record({"id": "Big_Unit", "category": "game_objects"})
	check(not ManagerState.object(transport.sent.back()["params"]).has("tag_offset"), "first request has no tag_offset")
	_answer(_latest_id(), {"id": "Big_Unit", "category": "game_objects", "variant_chain": ["Big_Unit"],
		"tags": [_tag("A"), _tag("B")], "truncated": true, "next_tag_offset": 2, "tag_count": 5, "tag_offset": 0})
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("tag_offset"), 2.0, "second slice requested")
	check(records.detail.is_empty(), "partial answer is not shown yet")
	_answer(_latest_id(), {"id": "Big_Unit", "category": "game_objects", "variant_chain": ["Big_Unit"],
		"tags": [_tag("C"), _tag("D", true)], "truncated": true, "next_tag_offset": 4, "tag_count": 5, "tag_offset": 2})
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("tag_offset"), 4.0, "third slice requested")
	_answer(_latest_id(), {"id": "Big_Unit", "category": "game_objects", "variant_chain": ["Big_Unit"],
		"tags": [_tag("E")], "tag_count": 5, "tag_offset": 4})
	check_equal(ManagerState.rows(records.detail.get("tags")).size(), 5, "all five tags merged")
	check(not records.detail.has("truncated"), "paging members dropped")
	check_equal(ManagerState.too_large_tags(records.detail), ["D"] as Array[String], "too_large tag named")
	check_contains(records.note, "too large", "note names the oversize tag")
	var table: RecordTable = RecordTable.build(records.detail, [], false)
	var effective: int = table.width() - 2
	check_equal(table.rows[3]["cells"][effective], RecordTable.TOO_LARGE_TEXT, "name and how only for the big tag")
	check_equal(table.rows[3]["how"], "own", "how kept")
	_finish_files()


func test_non_advancing_slice_stops() -> void:
	var records: RecordsModel = _open_records()
	records.select_record({"id": "X", "category": "game_objects"})
	_answer(_latest_id(), {"id": "X", "category": "game_objects", "tags": [_tag("A")], "truncated": true,
		"next_tag_offset": 0, "tag_count": 9, "tag_offset": 0})
	check_equal(ManagerState.rows(records.detail.get("tags")).size(), 1, "shown as is, no loop")
	_finish_files()


func test_small_detail_is_a_single_request() -> void:
	var records: RecordsModel = _open_records()
	records.select_record({"id": "X", "category": "game_objects"})
	var sent: int = transport.sent.size()
	_answer(_latest_id(), {"id": "X", "category": "game_objects", "tags": [_tag("A")]})
	check_equal(transport.sent.size(), sent, "no follow-up when not truncated")
	_finish_files()


func test_profile_locks_shown_and_refresh_silent_when_missing() -> void:
	_open_files(12)
	client.hello_result = {"protocol": {"major": 1, "minor": 12}, "capabilities": ["profile.locks"]}
	manager.refresh_locks()
	check_equal(ManagerState.object(transport.sent.back()).get("method"), "profile.locks", "locks requested")
	manager.refresh_locks()
	var sent: int = transport.sent.size()
	manager.refresh_locks()
	check_equal(transport.sent.size(), sent, "one locks request at a time")
	_answer(_latest_id(), {"locked": [{"profile": "fixture", "instances": [1, 3]}], "unreadable": [2]})
	check_equal(manager.lock_note("fixture"), "in use by instances 1, 3", "lock note")
	check_equal(manager.lock_note("other"), "", "other profile free")
	check(manager.selected_locked(), "selected profile read-only")
	check_equal(manager.unreadable_instances, [2] as Array[int], "unreadable kept")
	client.hello_result = {"protocol": {"major": 1, "minor": 11}, "capabilities": []}
	var before: int = transport.sent.size()
	manager.refresh_locks()
	check_equal(transport.sent.size(), before, "older service: no request, no error")
	check(manager.banner.is_empty(), "no banner")
	_finish_files()


func test_locked_save_error_shows_service_message_and_unreadable() -> void:
	_open_files(12)
	client.hello_result = {"protocol": {"major": 1, "minor": 12}, "capabilities": ["profile.save", "profile.locks"]}
	manager.busy = true
	manager._send("profile.save", {"profile": manager.selected})
	var id: int = _latest_id()
	transport.replies.append(JSON.stringify({"id": id, "error": {"code": "EAWR-MODS-SVC-0016",
		"message": "profile \"fixture\" is running in game instance 1 and cannot be changed",
		"data": {"profile": "fixture", "instances": [1], "unreadable": [2, 3]}}}))
	client.poll()
	check_contains(manager.banner, "running in game instance 1", "service message")
	check_contains(manager.banner, "whether instances 2, 3 are still running", "unreadable list")
	check_contains(manager.problem_copy, "instances 2, 3 could not be read", "Copy keeps the state-file wording")
	check_equal(ManagerState.object(transport.sent.back()).get("method"), "profile.locks", "locks refreshed after refusal")
	check(not manager.busy, "not busy")
	_finish_files()


func test_recorded_profile_locks_transcript_through_client() -> void:
	var replay: ReplayTransport = ReplayTransport.from_file("res://tests/transcripts/profile_locks.jsonl")
	var codes: Array[String] = []
	var locks: Array[Dictionary] = []
	var local: ModsServiceClient = ModsServiceClient.new(1)
	local.request_failed.connect(func(_id: int, _method: String, code: String, _message: String, _data: Dictionary) -> void:
		codes.append(code))
	local.response_received.connect(func(_id: int, method: String, result: Dictionary) -> void:
		if method == "profile.locks":
			locks.append(result))
	check(local.start(replay), "client starts")
	local.poll()
	check(local.has_capability("profile.locks"), "capability")
	local.request("profile.locks", {})
	local.poll()
	local.request("profile.save", {"profile": {"id": "p", "name": "P2", "layers": []}})
	local.poll()
	local.request("profile.delete", {"id": "p"})
	local.poll()
	check_equal(codes, ["EAWR-MODS-SVC-0016", "EAWR-MODS-SVC-0016"] as Array[String], "both refused")
	check_equal(locks.size(), 1, "locks answered")
	local.shutdown()


func test_explicit_refresh_sends_fresh_only_to_services_that_know_it() -> void:
	var records: RecordsModel = _open_records(13)
	records.refresh(true)
	check_equal(ManagerState.object(transport.sent.back()["params"]).get("fresh"), true, "Refresh sends fresh:true on 1.13")
	_answer(_latest_id(), {"rows": [], "total": 0})
	records.refresh()
	check(not ManagerState.object(transport.sent.back()["params"]).has("fresh"), "ordinary load sends no fresh")
	_answer(_latest_id(), {"rows": [], "total": 0})
	records.next_page()
	check(not ManagerState.object(transport.sent.back()["params"]).has("fresh"), "paging sends no fresh")
	_finish_files()
	var old: RecordsModel = _open_records(12)
	old.refresh(true)
	check(not ManagerState.object(transport.sent.back()["params"]).has("fresh"), "1.12 service never sees fresh")
	_finish_files()


func test_slice_chain_is_capped_with_visible_note() -> void:
	var records: RecordsModel = _open_records()
	records.select_record({"id": "Huge", "category": "game_objects"})
	for index: int in RecordsSlices.MAX_SLICES + 5:
		if not records.detail.is_empty():
			break
		_answer(_latest_id(), {"id": "Huge", "category": "game_objects", "tags": [_tag("T%d" % index)], "truncated": true,
			"next_tag_offset": index + 1, "tag_count": 100000, "tag_offset": index})
	check_equal(ManagerState.rows(records.detail.get("tags")).size(), RecordsSlices.MAX_SLICES, "stopped at the cap")
	check_contains(records.note, "only part of the tags loaded", "visible partial note")
	check(not records.detail.has("next_tag_offset"), "paging members dropped")
	_finish_files()


## The service's JSON numbers parse as floats; the loading note must not say "1 / 5.0".
func test_loading_note_tag_count_is_a_whole_number() -> void:
	var records: RecordsModel = _open_records()
	records.select_record({"id": "Big", "category": "game_objects"})
	_answer(_latest_id(), {"id": "Big", "category": "game_objects", "tags": [_tag("A")], "truncated": true,
		"next_tag_offset": 1, "tag_count": 5.0, "tag_offset": 0})
	check_equal(records.note, "Loading record tags: 1 / 5", "tag count has no decimals")
	_finish_files()


func test_failed_later_slice_strips_paging_members_and_keeps_too_large_note() -> void:
	var records: RecordsModel = _open_records()
	records.select_record({"id": "Big", "category": "game_objects"})
	_answer(_latest_id(), {"id": "Big", "category": "game_objects", "tags": [_tag("A", true)], "truncated": true,
		"next_tag_offset": 1, "tag_count": 3, "tag_offset": 0})
	transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {"code": "EAWR-MODS-SVC-0001", "message": "boom"}}))
	client.poll()
	check_equal(ManagerState.rows(records.detail.get("tags")).size(), 1, "gathered tags shown")
	for key: String in ["truncated", "next_tag_offset", "tag_offset"]:
		check(not records.detail.has(key), "%s stripped" % key)
	check_contains(records.note, "too large", "too_large note kept")
	check_contains(records.note, "boom", "error shown")
	_finish_files()


func test_empty_lock_instances_is_not_locked() -> void:
	_open_files(12)
	manager.service_locks = {"fixture": []}
	check(not manager.selected_locked(), "empty instances array is not a lock")
	manager.service_locks = {"fixture": [1]}
	check(manager.selected_locked(), "one instance locks")
	_finish_files()

func test_locked_profile_can_play_without_saving() -> void:
	_open_files(12)
	manager.service_locks = {"fixture": [1]}
	manager.instances = InstanceState.new("user://no-instance-files")
	manager.instances.rows = [{"id": 1, "verified": true}]
	manager.selected_status = "ok"
	manager.selected_launchable = true
	manager.loaded = true
	manager.game = {"root": "synthetic"}
	var played: Array[Dictionary] = []
	manager.play_requested.connect(func(profile: Dictionary, _root: String) -> void: played.append(profile))
	var settings_path: String = "user://test-multi-instance-settings.json"
	DirAccess.remove_absolute(settings_path)
	manager.names = LayerNames.new(settings_path)
	manager.names.set_check_mods_before_playing(false)
	var before: int = transport.sent.size()
	manager.save_launch(60, true)
	check_equal(played.size(), 1, "locked profile may play again")
	check_equal(transport.sent.size(), before, "no save is sent for locked profile")
	manager.instances.pending[2] = {"pid": 2, "profile": "another"}
	manager.instances.pending[3] = {"pid": 3, "profile": "another"}
	manager.instances.pending[4] = {"pid": 4, "profile": "another"}
	check(not manager.can_request_play(), "cap blocks another launch")
	DirAccess.remove_absolute(settings_path)
	_finish_files()

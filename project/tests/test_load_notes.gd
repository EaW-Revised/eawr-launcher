extends LoadCheckTestCase


func test_recorded_empty_exchange() -> void:
	var replay: ReplayTransport = ReplayTransport.from_file("res://tests/transcripts/loadnotes_empty.jsonl")
	var service: ModsServiceClient = ModsServiceClient.new()
	check(not replay.is_draft and service.start(replay), "recorded session opens")
	service.poll()
	var id: int = service.request("loadnotes.read", {"chain_fingerprint": "0".repeat(64)})
	check(id > 0, "recorded request accepted")
	service.poll()
	service.shutdown()
	check(replay.is_finished() and replay.last_error().is_empty(), replay.last_error())


func test_notes_states_and_profile_race() -> void:
	_open()
	var capabilities: Array = client.hello_result["capabilities"]
	capabilities.append("loadnotes.read")
	var model: ManagerModel = ManagerModel.new(client)
	var notes: LoadNotesModel = model.load_check.load_notes
	var scene: PackedScene = load("res://scenes/load_check.tscn")
	var view: LoadCheckView = scene.instantiate() as LoadCheckView
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(view)
	view.bind(model)
	var panel: VBoxContainer = view.get_node("%LoadNotes") as VBoxContainer
	var banner: Label = view.get_node("%LoadNotesBanner") as Label
	var text: TextEdit = view.get_node("%LoadNotesText") as TextEdit
	notes.select_profile("first")
	var old: int = _latest_id()
	notes.select_profile("second")
	var current: int = _latest_id()
	_answer(old, {"report": {"chain_fingerprint": "old"}, "current_chain_fingerprint": "old"})
	check(notes.report.is_empty(), "old profile response ignored")
	_answer(current, {"report": null, "current_chain_fingerprint": ""})
	check(not panel.visible, "missing notes are quiet")
	notes.select_profile("second")
	var report: Dictionary = {"chain_fingerprint": "abc", "groups": [{"layer": {"mod_id": "mod"},
		"file": "data/a.xml", "notes": [{"code": "EAWR-LOAD-0100", "class": "C",
		"action": "clamped", "message": "example", "authored_value": "99", "effective_value": "10"}]}]}
	_answer(_latest_id(), {"report": report, "current_chain_fingerprint": ""})
	check(panel.visible, "notes panel appears")
	check_contains(banner.text, "Unverified", "unavailable identity shown")
	check_contains(text.text, "data/a.xml", "group file shown")
	check_contains(text.text, "EAWR-LOAD-0100", "row shown")
	check_contains(text.text, "authored: 99", "authored value shown")
	notes.select_profile("second")
	_answer(_latest_id(), {"report": report, "current_chain_fingerprint": "different"})
	check_contains(banner.text, "different chain", "changed chain shown")
	notes.select_profile("second")
	transport.replies.append(JSON.stringify({"id": _latest_id(), "error": {"code": "EAWR-MODS-SVC-0014", "message": "bad notes"}}))
	client.poll()
	check_contains(banner.text, "0014", "error banner")
	check(model.banner.is_empty(), "error remains local to notes")
	capabilities.erase("loadnotes.read")
	notes.select_profile("second")
	check(not panel.visible, "legacy service has no notes panel")
	view.free()
	client.shutdown()

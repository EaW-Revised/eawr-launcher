extends LoadCheckTestCase


func test_recorded_empty_exchange() -> void:
	var replay: ReplayTransport = ReplayTransport.from_file("res://tests/transcripts/loadnotes_empty.jsonl")
	var service: ModsServiceClient = ModsServiceClient.new(1)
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
	check_contains(banner.text, "different load order", "changed load order shown")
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


func _many_notes(groups: int, per_group: int) -> Dictionary:
	var rows: Array = []
	for group_index: int in groups:
		var notes: Array = []
		for note_index: int in per_group:
			notes.append({"code": "EAWR-LOAD-0100", "class": "C", "action": "clamped", "message": "example %d" % note_index,
				"object": "unit%d" % group_index, "tag": "Tag", "authored_value": "99", "effective_value": "10"})
		rows.append({"layer": {"mod_id": "mod"}, "file": "data/file%d.xml" % group_index, "notes": notes})
	return {"chain_fingerprint": "abc", "truncated": true, "groups": rows}


func test_a_huge_notes_report_shows_a_bounded_text_and_says_how_many_more() -> void:
	_open()
	var notes: LoadNotesModel = LoadNotesModel.new(client)
	notes.report = _many_notes(40, 100)
	var text: String = notes.display_text()
	var lines: PackedStringArray = text.split("\n", false)
	check_equal(notes.total_notes, 4000, "all notes are counted")
	check_equal(notes.shown_notes, LoadNotesModel.MAX_SHOWN_NOTES, "only the first notes are listed")
	check_contains(text, "A: 0, B: 0, C: 4000; showing first %d of 4000 notes" % LoadNotesModel.MAX_SHOWN_NOTES, "the cut is announced")
	check_contains(text, "+%d more notes" % (4000 - LoadNotesModel.MAX_SHOWN_NOTES), "the cut list ends with how many more")
	check_contains(text, "Some notes or fields were truncated.", "the writer's own truncation line stays")
	check(lines.size() < LoadNotesModel.MAX_SHOWN_NOTES * 2 + 20, "the text holds a few hundred lines, not thousands")
	# A report that fits is shown whole, with no announcement.
	notes.report = _many_notes(2, 5)
	notes.revision += 1
	text = notes.display_text()
	check_equal(notes.shown_notes, 10, "a small report is whole")
	check(not text.contains("showing first"), "no cut line for a small report")
	check(not text.contains(" more note"), "no +N more line for a small report")
	client.shutdown()


func _note(code: String, note_class: String) -> Dictionary:
	return {"code": code, "class": note_class, "action": "refused" if note_class == "A" else "clamped", "message": "m"}


func test_refused_notes_late_in_the_chain_are_always_shown() -> void:
	_open()
	var notes: LoadNotesModel = LoadNotesModel.new(client)
	var early: Array = []
	for index: int in 400:
		early.append(_note("EAWR-LOAD-C%d" % index, "C"))
	var late: Array = [_note("EAWR-LOAD-A0", "A"), _note("EAWR-LOAD-B0", "B"), _note("EAWR-LOAD-A1", "A")]
	notes.report = {"groups": [{"layer": {"mod_id": "early"}, "file": "a.xml", "notes": early},
		{"layer": {"mod_id": "late"}, "file": "z.xml", "notes": late}]}
	var text: String = notes.display_text()
	check_equal(notes.total_notes, 403, "all notes counted")
	check_equal(notes.shown_notes, LoadNotesModel.MAX_SHOWN_NOTES, "the cap holds when class A fits")
	check_contains(text, "EAWR-LOAD-A0", "first refused note shown")
	check_contains(text, "EAWR-LOAD-A1", "second refused note shown")
	check_contains(text, "EAWR-LOAD-B0", "class B comes before class C")
	check(text.find("EAWR-LOAD-A0") < text.find("EAWR-LOAD-A1") and text.find("EAWR-LOAD-A1") < text.find("EAWR-LOAD-B0")
		and text.find("EAWR-LOAD-B0") < text.find("EAWR-LOAD-C0"), "severity order, stable inside a class")
	check_contains(text, "A: 2, B: 1, C: 400; showing first 300 of 403", "footer gives class totals")
	check_contains(text, "+103 more notes", "the +N more line counts the hidden class C notes")
	client.shutdown()


func test_class_a_notes_are_capped_too_with_a_more_line() -> void:
	_open()
	var notes: LoadNotesModel = LoadNotesModel.new(client)
	var early: Array = []
	for index: int in 400:
		early.append(_note("EAWR-LOAD-C%d" % index, "C"))
	# Thousands of class A notes (a big chain refusing everything) are cut at the same cap as B and C.
	var refused: Array = []
	for index: int in 3000:
		refused.append(_note("EAWR-LOAD-R%d" % index, "A"))
	notes.report = {"groups": [{"layer": {"mod_id": "m"}, "file": "a.xml", "notes": early},
		{"layer": {"mod_id": "late"}, "file": "z.xml", "notes": refused}]}
	var text: String = notes.display_text()
	var lines: PackedStringArray = text.split("\n", false)
	check_equal(notes.total_notes, 3400, "all notes counted")
	check_equal(notes.shown_notes, LoadNotesModel.MAX_SHOWN_NOTES, "class A stops at the cap")
	check_contains(text, "EAWR-LOAD-R0 ", "the first refused note is shown")
	check_contains(text, "EAWR-LOAD-R%d " % (LoadNotesModel.MAX_SHOWN_NOTES - 1), "refused notes up to the cap are shown")
	check(not text.contains("EAWR-LOAD-R%d " % LoadNotesModel.MAX_SHOWN_NOTES), "no refused note past the cap")
	check(not text.contains("EAWR-LOAD-C0 "), "no class C note is shown")
	check_contains(text, "+%d more notes" % (3400 - LoadNotesModel.MAX_SHOWN_NOTES), "the +N more line")
	check_contains(text, "A: 3000, B: 0, C: 400; showing first %d of 3400" % LoadNotesModel.MAX_SHOWN_NOTES,
		"footer keeps the class totals")
	check(lines.size() < LoadNotesModel.MAX_SHOWN_NOTES * 2 + 20, "the text holds a few hundred lines, not thousands")
	# One note over the cap: singular wording.
	refused.resize(LoadNotesModel.MAX_SHOWN_NOTES + 1)
	notes.report = {"groups": [{"layer": {"mod_id": "late"}, "file": "z.xml", "notes": refused}]}
	notes.revision += 1
	text = notes.display_text()
	check_contains(text, "+1 more note\n", "one hidden note says note")
	client.shutdown()


func test_the_notes_text_is_built_once_per_change() -> void:
	_open()
	var notes: LoadNotesModel = LoadNotesModel.new(client)
	notes.report = _many_notes(1, 3)
	var first: String = notes.display_text()
	notes.report = _many_notes(1, 6)  # Not announced to the model: the cached text is reused.
	check_equal(notes.display_text(), first, "an unchanged revision reuses the text")
	check_equal(notes.shown_notes, 3, "and does not recount")
	notes.revision += 1
	check(notes.display_text() != first, "a new revision rebuilds the text")
	check_equal(notes.shown_notes, 6, "the rebuilt text lists the new notes")
	client.shutdown()


func test_the_view_fills_the_notes_box_once_per_change_and_only_while_shown() -> void:
	_open()
	var capabilities: Array = client.hello_result["capabilities"]
	capabilities.append("loadnotes.read")
	var model: ManagerModel = ManagerModel.new(client)
	var notes: LoadNotesModel = model.load_check.load_notes
	var scene: PackedScene = load("res://scenes/load_check.tscn")
	var view: LoadCheckView = scene.instantiate() as LoadCheckView
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var tab: Control = Control.new()  # Stands for the tab container page: hiding it hides the whole view.
	tree.root.get_child(0).add_child(tab)
	tab.add_child(view)
	view.bind(model)
	var text: TextEdit = view.get_node("%LoadNotesText") as TextEdit
	var fills: Array[int] = [0]
	text.text_set.connect(func() -> void: fills[0] += 1)
	# Another tab is showing: the notes arrive, and the box stays untouched.
	tab.hide()
	notes.select_profile("big")
	_answer(_latest_id(), {"report": _many_notes(20, 50), "current_chain_fingerprint": "abc"})
	check_equal(fills[0], 0, "a hidden tab does not lay out the notes")
	check(text.text.is_empty(), "the box is still empty")
	# The tab is shown: one fill, bounded.
	tab.show()
	check_equal(fills[0], 1, "showing the tab fills the box once")
	check_contains(text.text, "showing first", "the shown text is the bounded one")
	# Many re-renders with the same notes (profile refreshes, status changes) do not touch the box again.
	for index: int in 25:
		model.changed.emit()
		view.render()
	check_equal(fills[0], 1, "re-rendering unchanged notes does not set the text again")
	# New notes: one more fill.
	notes.select_profile("big")
	_answer(_latest_id(), {"report": _many_notes(1, 2), "current_chain_fingerprint": "abc"})
	check_equal(fills[0], 2, "changed notes fill the box once more")
	tab.free()
	client.shutdown()

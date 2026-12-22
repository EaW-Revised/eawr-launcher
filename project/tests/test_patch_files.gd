extends DiffTestCase
## Submod patch files (mods service 1.20): the feature list, and a patch file from the player's own full copy.


func _files(path: String) -> Array[Dictionary]:
	return [{"path": path, "copy_id": path + "|mods:A1", "size": 5}]


func test_a_copy_becomes_a_patch_file_after_a_look_at_it() -> void:
	open_actions()
	actions.patch_file.start("data/xml/Game Constants.xml", "mods:A1")
	pump()
	check(actions.patch_file.preview.visible, "the text is shown first")
	check_equal(actions.patch_file.text.text, "<patch>\n</patch>\n", "the service's text")
	check(not actions.patch_file.text.editable, "as the service proved it")
	check_equal(actions.patch_file.patch_name.text, "game-constants", "a name made from the file's")
	check(service.saved.is_empty(), "nothing is written yet")
	actions.patch_file.patch_name.text = "my-range"
	actions.patch_file.preview.confirmed.emit()
	actions.patch_file.preview.hide()
	pump()
	check_equal(service.saved.size(), 1, "saved once")
	check_equal(service.saved[0].get("name"), "my-range", "under the chosen name")
	check_equal(service.saved[0].get("layer"), "mods:A1", "in the shown mod")
	check_equal(service.saved[0].get("path"), "data/xml/Game Constants.xml", "for that file")
	check_contains(messages[messages.size() - 1], "my-range.eawpatch", "said where")
	check_contains(messages[messages.size() - 1], "Edited copies", "and where the full copy went")
	check(not model.load_check.active, "no load check starts by itself")
	close_actions()


func test_what_cannot_be_a_patch_file_is_said_and_nothing_is_written() -> void:
	open_actions()
	service.draft = {"text": null, "problem": "the edited copy says the same as the file below it", "changes": 0, "base_layer": null, "notes": []}
	actions.patch_file.start("data/xml/a.xml", "mods:A1")
	pump()
	check(not actions.patch_file.preview.visible, "no window")
	check_equal(messages[messages.size() - 1], "No patch file was made: the edited copy says the same as the file below it.", "why")
	service.refuse = {"patches.draft": ServiceProtocol.SVC_BUSY}
	actions.patch_file.start("data/xml/a.xml", "mods:A1")
	pump()
	check_contains(messages[messages.size() - 1], "Try again in a moment", "busy")
	service.refuse = {"patches.save": ServiceProtocol.SVC_PROFILE_LOCKED}
	service.draft = {"text": "<patch>", "problem": null, "changes": 1, "base_layer": "mods:B1", "notes": []}
	actions.patch_file.start("data/xml/a.xml", "mods:A1")
	pump()
	actions.patch_file.preview.confirmed.emit()
	actions.patch_file.preview.hide()
	pump()
	check_equal(messages[messages.size() - 1], "Nothing was saved: a running game uses this profile. Close it first.", "locked")
	check(service.saved.is_empty(), "nothing was written")
	close_actions()


func test_which_files_fit() -> void:
	open_actions()
	var flow: PatchFileFlow = actions.patch_file
	check(flow.fits(_files("data/xml/a.xml"), "mods:A1"), "text in the player's own mod")
	check(not flow.fits(_files("data/text/mastertextfile_english.dat"), "mods:A1"), "not a string table")
	check(not flow.fits(_files("data/xml/a.xml"), "workshop:1"), "not a Workshop mod")
	var two: Array[Dictionary] = _files("data/a.xml")
	two.append_array(_files("data/b.xml"))
	check(not flow.fits(two, "mods:A1"), "one file at a time")
	check(PatchFileFlow.good_name("lobby-rows_2") and not PatchFileFlow.good_name("Lobby") and not PatchFileFlow.good_name("") \
		and not PatchFileFlow.good_name("a/b") and not PatchFileFlow.good_name("a".repeat(61)), "names")
	check_equal(PatchFileFlow.suggested("data/x/" + "B".repeat(80) + ".lua").length(), 60, "a long name is cut")
	close_actions()


func test_the_buttons_leave_the_note_its_width() -> void:
	open_actions()
	var view: ConflictFilesView = ConflictFilesView.new()
	check(view.patch.get_parent() == view.note.get_parent(), "the note stands beside Edit as patch")
	check_equal(view.patch.get_parent().get_child_count(), 3, "with the load check button and nothing else")
	view.free()
	close_actions()


func test_an_older_service_has_no_patch_files() -> void:
	open_actions()
	check(actions.patch_file.available() and actions.features.available(), "1.20")
	var old: FakeCopyService = FakeCopyService.new()
	old.patch_methods = false
	var client: ModsServiceClient = ModsServiceClient.new(1)
	client.start(old)
	client.poll()
	check(not CopySource.new(client).has_patch_files(), "1.19")
	client.shutdown()
	close_actions()


func test_the_features_of_a_load_order() -> void:
	open_actions()
	service.features = [
		{"name": "tray", "layer": "mods:A1", "state": "fits", "problem": null, "files": ["data/scripts/a.lua"], "notes": ["Xml/A.xml: already there"]},
		{"name": "lobby-rows", "layer": "mods:A1", "state": "unfit", "problem": "Xml/B.xml, change 2: expected 5,\nfound 6", "files": [], "notes": []}]
	actions.features.name_of = func(key: String) -> String: return "My " + key
	actions.features.open()
	check_contains(actions.features.summary.text, "Reading", "says that it reads")
	pump()
	check_contains(actions.features.summary.text, "2 features", "how many")
	check_contains(actions.features.summary.text, "1 of them does not fit", "and how many do not fit")
	var rows: Array[TreeItem] = actions.features.tree.get_root().get_children()
	check_equal(rows.size(), 2, "one row each")
	check_equal(rows[0].get_text(0) + "|" + rows[0].get_text(1) + "|" + rows[0].get_text(2), "tray|My mods:A1|Fits", "a feature that fits")
	check(rows[0].collapsed and not rows[1].collapsed, "only what does not fit is open")
	check_equal(rows[0].get_child(0).get_text(0), "Merged into data/scripts/a.lua", "what it changes")
	check_equal(rows[1].get_text(2), "Does not fit", "state")
	check_equal(rows[1].get_child(0).get_text(0), "Xml/B.xml, change 2: expected 5, found 6", "why")
	service.features = []
	actions.features.open()
	pump()
	check_contains(actions.features.summary.text, "No submod", "none")
	service.refuse = {"patches.list": "EAWR-MODS-SVC-0011"}
	actions.features.open()
	pump()
	check_contains(actions.features.summary.text, "refused here", "an error is said")
	close_actions()

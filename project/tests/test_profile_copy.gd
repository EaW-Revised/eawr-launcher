extends ManagerTestCase
## Copy/Rename/Delete/Play against a service that stores profiles by id (launcher issue: Play used another profile's list).

var _launched: Array[Dictionary] = []


func _model(service: FakeProfileService, preferred: String) -> ManagerModel:
	_transport = null
	var client: ModsServiceClient = ModsServiceClient.new(1)
	DirAccess.remove_absolute(NAMES_PATH)
	var names: LayerNames = LayerNames.new(NAMES_PATH)
	if not preferred.is_empty():
		names.remember_launched_profile(preferred)
	var model: ManagerModel = ManagerModel.new(client, names)
	model.profile_lists.state.directory = "user://test-profile-copy-" + Crypto.new().generate_random_bytes(8).hex_encode()
	model.play_requested.connect(func(profile: Dictionary, _root: String) -> void: _launched.append(profile.duplicate(true)))
	check(client.start(service), "fake service opens")
	client.poll()
	model.begin()
	_pump(model)
	check(model.loaded and not model.busy, "bootstrap finished")
	return model


func _service() -> FakeProfileService:
	var service: FakeProfileService = FakeProfileService.new()
	service.add_profile("alpha", "Alpha", ["mods:A1"])
	service.add_profile("bravo", "Bravo", ["mods:B1"])
	return service


func _keys(profile: Dictionary) -> Array[String]:
	var keys: Array[String] = []
	for entry: Dictionary in ManagerModel.rows(profile.get("layers")):
		keys.append(str(entry.get("key")))
	return keys


func _stored_keys(service: FakeProfileService, id: String) -> Array[String]:
	return _keys(ManagerModel.object(service.store.get(id)))


func _cleanup(model: ManagerModel) -> void:
	var directory: String = model.profile_lists.state.directory
	if DirAccess.dir_exists_absolute(directory):
		for file: String in DirAccess.get_files_at(directory):
			DirAccess.remove_absolute(directory.path_join(file))
		DirAccess.remove_absolute(directory)
	model.client.shutdown()


func test_save_arguments_without_play_then_copy_rename_delete() -> void:
	var service: FakeProfileService = _service()
	var model: ManagerModel = _model(service, "alpha")
	var screen: ManagerScreen = _screen(model)
	var text: String = '--eawr-frame-diag-csv "my folder/frames.csv"'
	(screen.get_node("%LaunchArguments") as LineEdit).text = text
	(screen.get_node("%SaveLaunch") as Button).pressed.emit()
	_pump(model)
	check(_launched.is_empty(), "Save does not play")
	check_equal(model.names.launch_arguments("alpha"), text, "Save persists the field")
	model.copy_profile("Copy with arguments")
	_pump(model)
	var copy_id: String = str(model.selected.get("id"))
	check(copy_id != "alpha", "selected the copy")
	check_equal(model.names.launch_arguments(copy_id), text, "copy inherits arguments")
	model.rename_profile("Renamed copy")
	_pump(model)
	check_equal(str(model.selected.get("name")), "Renamed copy", "copy renamed")
	check_equal(model.names.launch_arguments(copy_id), text, "rename keeps arguments")
	model.delete_profile()
	_pump(model)
	check_equal(model.names.launch_arguments(copy_id), "", "delete removes arguments")
	check_equal(model.names.launch_arguments("alpha"), text, "source keeps arguments")
	screen.free()
	_cleanup(model)


func test_copy_selects_and_plays_the_copy_and_leaves_other_profiles_alone() -> void:
	var service: FakeProfileService = _service()
	var model: ManagerModel = _model(service, "alpha")
	check_equal(str(model.selected.get("id")), "alpha", "starts on alpha")
	model.copy_profile("Alpha copy")
	_pump(model)
	var copy_id: String = str(model.selected.get("id"))
	check(copy_id != "alpha" and copy_id != "bravo", "the copy has its own id")
	check_equal(str(model.selected.get("name")), "Alpha copy", "the copy is selected")
	check_equal(_stored_keys(service, copy_id), ["mods:A1"] as Array[String], "copy holds the source list")
	check_equal(_stored_keys(service, "alpha"), ["mods:A1"] as Array[String], "source keeps its list")
	check_equal(_stored_keys(service, "bravo"), ["mods:B1"] as Array[String], "other profile keeps its list")
	var screen: ManagerScreen = _screen(model)
	var picker: OptionButton = screen.get_node("%ProfilePicker") as OptionButton
	check_equal(picker.get_item_text(picker.selected).begins_with("Alpha copy"), true, "picker highlights the selected copy")
	model.save_launch(60, true)
	_pump(model)
	check_equal(_launched.size(), 1, "Play launched once")
	check_equal(str(_launched[0].get("id")), copy_id, "Play launches the copy")
	check_equal(_keys(_launched[0]), ["mods:A1"] as Array[String], "Play uses the copy's list")
	screen.free()
	_cleanup(model)


func test_copy_then_change_the_copy_then_reload_keeps_each_list() -> void:
	var service: FakeProfileService = _service()
	var model: ManagerModel = _model(service, "alpha")
	model.copy_profile("Alpha copy")
	_pump(model)
	var copy_id: String = str(model.selected.get("id"))
	# Give the copy another mod through the same path the order editor uses.
	var edited: Dictionary = model.selected.duplicate(true)
	edited["layers"] = [FakeProfileService.layer("mods:C1")]
	model.save_order(edited)
	_pump(model)
	check_equal(_stored_keys(service, copy_id), ["mods:C1"] as Array[String], "copy edited")
	check_equal(_stored_keys(service, "alpha"), ["mods:A1"] as Array[String], "source untouched by the edit")
	_cleanup(model)
	# "Restart": a fresh model over the same stored profiles.
	var again: ManagerModel = _model(service, copy_id)
	check_equal(str(again.selected.get("id")), copy_id, "restart selects the copy")
	check_equal(_keys(again.selected), ["mods:C1"] as Array[String], "restart shows the copy's list")
	var screen: ManagerScreen = _screen(again)
	var picker: OptionButton = screen.get_node("%ProfilePicker") as OptionButton
	check(picker.get_item_text(picker.selected).begins_with("Alpha copy"), "picker matches after restart")
	screen.free()
	_cleanup(again)


func test_select_other_profile_then_copy_copies_that_profile() -> void:
	var service: FakeProfileService = _service()
	var model: ManagerModel = _model(service, "alpha")
	model.select_profile("bravo")
	_pump(model)
	model.copy_profile("Bravo copy")
	_pump(model)
	check_equal(_stored_keys(service, str(model.selected.get("id"))), ["mods:B1"] as Array[String], "copy of bravo holds bravo's list")
	check_equal(_stored_keys(service, "alpha"), ["mods:A1"] as Array[String], "alpha untouched")
	_cleanup(model)


func test_rename_and_delete_keep_the_selection_and_other_lists() -> void:
	var service: FakeProfileService = _service()
	var model: ManagerModel = _model(service, "bravo")
	model.rename_profile("Bravo renamed")
	_pump(model)
	check_equal(str(model.selected.get("id")), "bravo", "rename keeps the id selected")
	check_equal(_stored_keys(service, "bravo"), ["mods:B1"] as Array[String], "rename keeps the list")
	check_equal(_stored_keys(service, "alpha"), ["mods:A1"] as Array[String], "rename leaves alpha alone")
	model.delete_profile()
	_pump(model)
	check(not service.store.has("bravo"), "bravo deleted")
	check_equal(str(model.selected.get("id")), "alpha", "the remaining profile is selected")
	check_equal(_keys(model.selected), ["mods:A1"] as Array[String], "and shows its own list")
	_cleanup(model)


func test_screen_copy_dialog_selects_the_copy_and_play_uses_it() -> void:
	var service: FakeProfileService = _service()
	var model: ManagerModel = _model(service, "alpha")
	var screen: ManagerScreen = _screen(model)
	var picker: OptionButton = screen.get_node("%ProfilePicker") as OptionButton
	# Pick Bravo through the dropdown, then copy it through the dialog.
	picker.select(2)
	picker.item_selected.emit(2)
	_pump(model)
	check_equal(str(model.selected.get("id")), "bravo", "dropdown selected bravo")
	screen._edit("Copy")
	(screen.get_node("%NameInput") as LineEdit).text = "Bravo MP Fix"
	screen._confirm_edit()
	_pump(model)
	var copy_id: String = str(model.selected.get("id"))
	check_equal(str(model.selected.get("name")), "Bravo MP Fix", "copy selected")
	check(picker.get_item_text(picker.selected).begins_with("Bravo MP Fix"), "dropdown highlights the copy, got " + picker.get_item_text(picker.selected))
	check_equal((screen.get_node("%Profiles") as ItemList).get_selected_items(), PackedInt32Array([picker.selected]), "list and dropdown agree")
	model.save_launch(60, true)
	_pump(model)
	check_equal(_launched.size(), 1, "launched")
	check_equal(str(_launched[0].get("id")), copy_id, "launched the copy")
	check_equal(_keys(_launched[0]), ["mods:B1"] as Array[String], "with the copy's list")
	check_equal(_stored_keys(service, "alpha"), ["mods:A1"] as Array[String], "alpha untouched")
	screen.free()
	_cleanup(model)


func test_play_refuses_an_enabled_missing_mod_instead_of_playing_without_it() -> void:
	var service: FakeProfileService = _service()
	service.add_profile("gone", "With missing fix", ["mods:A1", "mods:GONE"])
	var model: ManagerModel = _model(service, "gone")
	check_equal(str(model.selected.get("id")), "gone", "profile selected")
	check(not model.can_request_play(), "Play is not offered")
	model.save_launch(60, true)
	_pump(model)
	check_equal(_launched.size(), 0, "nothing launched")
	check_contains(model.banner, "GONE", "the banner names the missing mod")
	check_contains(model.banner, "not installed", "and says why")
	check_contains(model.banner, "turn it off", "and what to do")
	model._load_check_finished(true)
	check_equal(_launched.size(), 0, "a finished load check does not launch it either")
	check_contains(PlayReason.text(model, false), "GONE", "the disabled Play button names it too")
	_cleanup(model)


func test_play_names_every_enabled_missing_mod() -> void:
	var service: FakeProfileService = _service()
	service.add_profile("gone", "Two missing", ["mods:GONE1", "mods:A1", "mods:GONE2"])
	var model: ManagerModel = _model(service, "gone")
	check(not model.can_request_play(), "Play is not offered")
	model.save_launch(60, true)
	_pump(model)
	check_equal(_launched.size(), 0, "nothing launched")
	check_contains(model.banner, "2 mods are not installed", "the banner counts them")
	check_contains(model.banner, "GONE1", "names the first")
	check_contains(model.banner, "GONE2", "and the second")
	check(not model.banner.contains("A1"), "but not the installed one")
	_cleanup(model)


func test_missing_mods_are_counted_per_layer_key_not_per_name() -> void:
	# #121 review: two different missing mods with the same display name are both counted and named; the same
	# key listed twice is one mod.
	var service: FakeProfileService = _service()
	service.add_profile("gone", "Same names", ["mods:GONE1", "mods:GONE2", "mods:GONE1"])
	var model: ManagerModel = _model(service, "gone")
	model.rename_layer("mods:GONE1", "Same Mod")
	model.rename_layer("mods:GONE2", "Same Mod")
	var found: PackedStringArray = MissingMods.labels(model)
	check_equal(found.size(), 2, "two keys, two entries: " + ", ".join(found))
	check_equal(found[0], "Same Mod (GONE1)", "the first names its own folder, not its key (#98)")
	check_equal(found[1], "Same Mod (GONE2)", "the second names its own folder")
	check_contains(MissingMods.note(model), "2 mods are not installed", "the refusal counts both")
	_cleanup(model)


func test_the_instance_note_rechecks_the_queued_profile_not_the_selected_one() -> void:
	# #121 review: after the first-extra-instance note, Play re-checks the profile it queued, even when another
	# profile is selected by then.
	var service: FakeProfileService = _service()
	service.add_profile("gone", "With missing fix", ["mods:A1", "mods:GONE"])
	var model: ManagerModel = _model(service, "gone")
	var queued: Dictionary = ManagerModel.object(service.store.get("alpha")).duplicate(true)
	check(model.refuse_download(), "the selected profile is refused")
	check_equal(model.download_note(queued), "", "the queued profile has every mod")
	check(not model.refuse_download(queued), "so the queued Play is not refused for the selected one")
	check_contains(model.download_note(model.selected.duplicate(true)), "GONE", "a queued missing profile is still refused")
	var main: String = FileAccess.get_file_as_string("res://src/main.gd")
	var start: int = main.find("func _play_after_note")
	var body: String = main.substr(start, main.find("
func ", start + 10) - start)
	check(body.contains("refuse_download(_queued_profile)"), "main.gd re-checks the queued profile")
	_cleanup(model)


func test_play_allows_a_disabled_missing_mod() -> void:
	var service: FakeProfileService = _service()
	service.add_profile("gone", "Missing but off", ["mods:A1", "mods:GONE"])
	ManagerModel.rows(ManagerModel.object(service.store.get("gone")).get("layers"))[1]["enabled"] = false
	var model: ManagerModel = _model(service, "gone")
	check_equal(MissingMods.note(model), "", "a disabled missing mod is not a blocker")
	check_equal(model.download_note(), "", "nor is it a download note")
	model.save_launch(60, true)
	_pump(model)
	check_equal(_launched.size(), 1, "Play goes ahead")
	_cleanup(model)


func test_play_allows_a_profile_with_every_mod_present() -> void:
	var service: FakeProfileService = _service()
	service.add_profile("full", "All here", ["mods:A1", "mods:B1"])
	var model: ManagerModel = _model(service, "full")
	check(model.can_request_play(), "Play is offered")
	check_equal(MissingMods.labels(model).size(), 0, "nothing flagged missing")
	model.save_launch(60, true)
	_pump(model)
	check_equal(_launched.size(), 1, "Play goes ahead")
	check_equal(_keys(_launched[0]), ["mods:A1", "mods:B1"] as Array[String], "with the whole list")
	_cleanup(model)


func test_order_note_counts_one_or_several_missing_layers() -> void:
	var rows: OrderListRows = OrderListRows.new()
	check_equal(rows.missing_notice(), "", "nothing missing, no note")
	rows.missing.append("Alpha")
	check_contains(rows.missing_notice(), "Alpha is no longer installed", "one layer")
	rows.missing.append("Bravo")
	check_contains(rows.missing_notice(), "Alpha, Bravo are no longer installed", "several layers")
	check_contains(rows.missing_notice(), "until you remove them", "plural to the end")

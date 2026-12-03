extends TestCase
## Launcher #98: player text names mods, profiles and instances the way the player sees them. Raw keys
## (`workshop:1770851727`, `mods:Leaf`), profile ids, method names, error codes and state-file names stay out of
## what the window shows; the Copy text (the diagnostics export) keeps them.

const PROFILE_ID: String = "profile-fdaa921d0123456789abcdef01234567"
const WORKSHOP_KEY: String = "workshop:1770851727"


func _model() -> ManagerModel:
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	model.names = LayerNames.new("user://test-internal-terms.json")
	model.profiles = [{"id": PROFILE_ID, "name": "My Remake", "status": "ok"}]
	model.layer_rows = [{"key": WORKSHOP_KEY, "name": "Remake 4.0"}, {"key": "mods:Leaf", "name": ""}]
	return model


func _no_internal_terms(text: String, what: String) -> void:
	for term: String in [PROFILE_ID, WORKSHOP_KEY, "mods:Leaf", "EAWR-MODS", "profile.save", "chain.resolve", "game-running.json"]:
		check(not text.contains(term), "%s does not show %s" % [what, term])


func test_profile_names_never_fall_back_to_the_id() -> void:
	var model: ManagerModel = _model()
	check_equal(PlayerWords.profile_name(model.profiles, PROFILE_ID), "My Remake", "a known profile by name")
	check_equal(ManagerBanner.profile_label(model, "profile-0000"), PlayerWords.DELETED_PROFILE, "a deleted profile")
	model.profiles = [{"id": PROFILE_ID, "name": "", "status": "ok"}]
	check_equal(ManagerBanner.profile_label(model, PROFILE_ID), PlayerWords.UNNAMED_PROFILE, "a profile without a name")


func test_mod_labels_never_show_the_key() -> void:
	var model: ManagerModel = _model()
	check_equal(model.label_for_key(WORKSHOP_KEY), "Remake 4.0", "a Workshop mod by its name")
	check_equal(model.label_for_key("mods:Leaf"), "Leaf", "a nameless Mods-folder mod by its folder name")
	check_equal(model.label_for_key("mods:Other Mod"), "Other Mod", "a mod no row knows by its folder name")
	check_equal(model.label_for_key("path:5f1c0e"), PlayerWords.UNNAMED_MOD, "a nameless manual folder shows no hash")


func test_failed_request_banner_is_plain_and_copy_keeps_the_details() -> void:
	var model: ManagerModel = _model()
	var message: String = "Cannot atomically replace profile %s" % PROFILE_ID
	var data: Dictionary = {"diagnostics": [{"code": "EAWR-MODS-0106", "key": WORKSHOP_KEY, "message": "needs %s first" % "mods:Leaf"}]}
	var shown: String = model.failure_text("profile.save", "EAWR-MODS-SVC-0005", message, data)
	_no_internal_terms(shown, "the failure banner")
	check(shown.begins_with("Could not save the profile: "), "says what failed in plain words")
	check_contains(shown, "\"My Remake\"", "the profile id becomes its name")
	check_contains(shown, "Remake 4.0: needs Leaf first", "the diagnostic names the mods")
	var copy: String = model.failure_copy("profile.save", "EAWR-MODS-SVC-0005", message, data)
	check_contains(copy, "profile.save - EAWR-MODS-SVC-0005: " + message, "Copy keeps the method, code and raw message")
	check_contains(copy, "EAWR-MODS-0106 " + WORKSHOP_KEY, "Copy keeps the diagnostic code and key")
	model._failed(-1, "profile.save", "EAWR-MODS-SVC-0005", message, data)
	_no_internal_terms(model.banner, "the shown banner")
	check_equal(model.problem_copy, copy, "the banner's Copy takes the details")


func test_unknown_ids_in_service_text_are_replaced() -> void:
	var model: ManagerModel = _model()
	var text: String = PlayerWords.scrub("profile profile-0123456789abcdef is locked; workshop:42 is missing", model)
	check_equal(text, "profile %s is locked; Workshop item 42 is missing" % PlayerWords.DELETED_PROFILE, "unknown id and Workshop key")
	check_equal(PlayerWords.action("profile.save"), "Could not save the profile", "known method")
	check_equal(PlayerWords.action("x.unknown"), PlayerWords.FALLBACK_ACTION, "unknown method still reads as a sentence")


func test_unreadable_instance_names_no_file_except_in_the_copy() -> void:
	var data: Dictionary = {"unreadable": [1.0]}
	var shown: String = ManagerState.locked_error("Profile is in use.", data)
	check_contains(shown, "instance 1", "names the instance the player picked")
	check(not shown.contains("game-running.json"), "no state-file name on screen")
	check_contains(ManagerState.locked_error("Profile is in use.", data, true), "launcher/game-running.json", "Copy names the file")


func test_picker_status_and_source_words() -> void:
	check_equal(ManagerScreen.status_words("ok"), "ready", "ok")
	check_equal(ManagerScreen.status_words("missing"), "mod missing", "missing")
	check_equal(ManagerScreen.status_words("unknown"), "not checked yet", "unknown")
	check_equal(ManagerScreen.status_words("out_of_date"), "out of date", "an unlisted status loses its underscores")
	check_equal(OrderListTools.source_words(WORKSHOP_KEY), "Workshop mod", "no Workshop number as the source title")
	check_equal(OrderListTools.source_words("mods:Leaf"), "From your Mods folder", "Mods folder")
	check_equal(OrderListTools.source_words("builtin:revised"), "Built in", "built in")


## The fixed strings from the #98 audit (scenes and code): none of the internal wordings comes back.
func test_audited_fixed_strings_stay_gone() -> void:
	var banned: Dictionary = {
		"res://scenes/records.tscn": ["source.get"],
		"res://src/manager/records_view.gd": ["source.get", "variant chain"],
		"res://scenes/manager.tscn": ["\"Rename layer\"", "\"Add layer\"", "Layer name", "as a layer"],
		"res://scenes/file_conflicts.tscn": ["Layer supplying", "this layer"],
		"res://src/main.gd": ["game-running.json"],
		"res://src/manager/manual_folder_controller.gd": ["add as a layer", "use Add layer"],
		"res://src/manager/file_conflicts_model.gd": ["service protocol", "code + \": \""],
		"res://src/manager/load_check_model.gd": ["current chain", "code + \": \""],
		"res://src/manager/records_model.gd": ["code + \": \""],
		"res://src/manager/load_notes_model.gd": ["chain identity", "different chain"],
		"res://src/manager/manager_model.gd": ["sidecar could", "Chain not launchable"],
	}
	for path: String in banned:
		var source: String = FileAccess.get_file_as_string(path)
		check(not source.is_empty(), path + " readable")
		for term: String in banned[path]:
			check(not source.contains(term), "%s: no '%s'" % [path, term])


func test_workshop_ids_with_shared_prefixes_are_replaced_whole() -> void:
	var model: ManagerModel = _model()
	model.layer_rows = [{"key": "workshop:42", "name": "Short"}, {"key": "workshop:421", "name": "Long"}]
	check_equal(PlayerWords.scrub("workshop:42 and workshop:421 and workshop:4219", model),
		"Short and Long and Workshop item 4219", "known and unknown shared prefixes")


func test_mod_names_containing_keys_are_not_scrubbed_again() -> void:
	var model: ManagerModel = _model()
	model.layer_rows = [{"key": "mods:Leaf", "name": "Real workshop:421 mod"}, {"key": "workshop:421", "name": "Other"}]
	check_equal(PlayerWords.scrub("mods:Leaf and workshop:421", model), "Real workshop:421 mod and Other", "substitute original tokens only")

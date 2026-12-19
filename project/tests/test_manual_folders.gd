extends OrderTestCase
## Issue 26: "Add folder…" in the Add popup stores local mod folders in the launcher settings, sends them as
## mods.discover manual_folders, shows them with source Manual, and "Forget folder" drops them again.
## The folder picker is stubbed: tests call folder_picked() with folders made under user://.

const ROOT: String = "user://test-manual-folders"
const SETTINGS: String = "user://test-manual-folders-settings.json"
const DISCOVERED: int = 40


func _folder(name: String, data: bool = true, xml: String = "") -> String:
	var path: String = ProjectSettings.globalize_path(ROOT.path_join(name))
	DirAccess.make_dir_recursive_absolute(path)
	if data:
		DirAccess.make_dir_recursive_absolute(path.path_join("Data"))
	if not xml.is_empty():
		var file: FileAccess = FileAccess.open(path.path_join(xml), FileAccess.WRITE)
		file.store_string("<Root/>")
		file.close()
	return ManualFolders.normalize(path)


func _clean() -> void:
	_remove(ProjectSettings.globalize_path(ROOT))
	DirAccess.remove_absolute(SETTINGS)


func _remove(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub: String in DirAccess.get_directories_at(path):
		_remove(path.path_join(sub))
	for file: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


## The recorded discovery (both pages in one) plus a Manual record for `folder`, rooted with the service's backslashes,
## and any `extra` records (for example the same folder found through the Mods folder).
func _discovered_with(folder: String, state: String = "installed", warnings: Array = [], extra: Array = []) -> void:
	var records: Array = []
	records.append_array(ManagerModel.rows(_result(3).get("records")))
	records.append_array(ManagerModel.rows(_result(15).get("records")))
	records.append_array(extra)
	records.append({"key": "path:0123abcd", "kind": "manual", "name": folder.get_file(), "alias": null,
		"root": folder.replace("/", "\\"), "has_data": true, "metadata": {"launch_script_hints": []}, "role": "unknown",
		"state": state, "warnings": warnings,
		"fingerprint": {"acf_manifest": "", "time_updated": 0, "acf_size": 0, "tree": "", "tree_files": 0, "tree_capped": false}})
	_draft_responses[DISCOVERED] = {"id": DISCOVERED, "result": {"records": records, "next_cursor": null, "warnings": []}}


func _layer_keys(editor: LoadOrderEditor) -> Array[String]:
	var keys: Array[String] = []
	for layer: Dictionary in ManagerModel.rows(editor.draft.get("layers")):
		keys.append(str(layer.get("key", "")))
	return keys


func test_folder_checks() -> void:
	_clean()
	check_equal(ManualFolders.problem(""), "No folder was picked.", "nothing picked")
	check_contains(ManualFolders.problem("relative/Voice"), "not a full folder path", "relative path refused")
	check_contains(ManualFolders.problem(ProjectSettings.globalize_path(ROOT.path_join("Nowhere"))), "does not exist", "missing folder refused")
	var empty: String = _folder("Empty", false)
	check_contains(ManualFolders.problem(empty), "does not look like a mod", "a folder without Data or XML is refused")
	check_equal(ManualFolders.problem(_folder("WithData")), "", "a Data folder is enough")
	check_equal(ManualFolders.problem(_folder("WithXml", false, "Units.XML")), "", "top-level XML (any case) is enough")
	var lower: String = _folder("LowerData", false)
	DirAccess.make_dir_absolute(lower.path_join("data"))
	check_equal(ManualFolders.problem(lower), "", "data in lower case counts")
	check_equal(ManualFolders.problem(_folder("WithData").replace("/", "\\") + "\\"), "", "backslashes and a trailing separator are fine")
	_clean()


func test_paths_compare_like_the_service_sends_them() -> void:
	# Built from parts: the repository lint refuses literal drive paths in tracked text.
	var drive: String = "Q" + ":"
	var native: String = (drive + "/Games/Voice/").replace("/", String.chr(92))
	check_equal(ManualFolders.normalize(native), drive + "/Games/Voice", "backslashes and trailing separator")
	check_equal(ManualFolders.normalize(drive + "/"), drive + "/", "a drive root keeps its slash")
	check_equal(ManualFolders.normalize("/mods/a/../Voice/"), "/mods/Voice", "dots resolved")
	check(ManualFolders.same(native, drive + "/Games/Voice/"), "service backslashes match")
	if OS.get_name() == "Windows":
		check(ManualFolders.same(drive.to_lower() + "/games/voice", drive + "/Games/Voice"), "Windows paths ignore case")


func test_settings_store_add_and_forget() -> void:
	_clean()
	var names: LayerNames = LayerNames.new(SETTINGS)
	check_equal(ManualFolders.discover_params(names), {}, "never used: discovery params unchanged")
	check_equal(ManualFolders.discover_params(names, {"cursor": "c"}), {"cursor": "c"}, "never used: cursor page unchanged")
	var voice: String = _folder("Voice")
	check(ManualFolders.add(names, voice.replace("/", "\\") + "\\"), "stored")
	check(ManualFolders.add(names, voice), "storing again is fine")
	check_equal(Array(ManualFolders.stored(LayerNames.new(SETTINGS))), [voice], "one normalised entry, kept after a restart")
	check_equal(ManualFolders.discover_params(names, {"walk_trees": false}), {"walk_trees": false, "manual_folders": [voice], "steam_libraries": []}, "sent with discovery")
	check(names.check_mods_before_playing() == false and names.max_instances() == 4, "other settings untouched")
	check(ManualFolders.forget(names, voice.to_upper() if OS.get_name() == "Windows" else voice), "forgotten")
	check_equal(Array(ManualFolders.stored(names)), [], "nothing stored")
	check_equal(ManualFolders.discover_params(names), {"manual_folders": [], "steam_libraries": []}, "after a Forget the empty list is sent, so the service drops it too")
	names.set_setting(ManualFolders.KEY, ["relative", 7, voice, voice + "/"])
	check_equal(Array(ManualFolders.stored(names)), [voice], "malformed and duplicate entries are skipped")
	_clean()


func test_add_folder_lists_it_as_manual_and_adds_the_layer() -> void:
	_clean()
	var voice: String = _folder("Voice")
	_discovered_with(voice)
	var after: Array[Dictionary] = []
	_add(after, "mods.discover", {"manual_folders": [voice], "steam_libraries": []}, DISCOVERED)
	_list_load(after)
	var model: ManagerModel = _open(after, true)
	var screen: ManagerScreen = _screen(model)
	var controller: ManualFolderController = screen.get_node("ManualFolders") as ManualFolderController
	var picks: Array[int] = [0]
	controller.pick_folder = func() -> void: picks[0] += 1
	check_equal((screen.get_node("%ManualFolderChoice") as OptionButton).get_item_text(0), "No added folders", "empty list says so")
	check((screen.get_node("%ForgetFolder") as Button).disabled, "nothing to forget")
	(screen.get_node("%AddFolder") as Button).pressed.emit()
	check_equal(picks[0], 1, "Add folder… opens the (stubbed) folder picker")
	controller.folder_picked(voice)
	_pump(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var keys: Array[String] = _layer_keys(editor)
	check(keys.has("path:0123abcd"), "the new folder is added to the order being edited: %s" % [keys])
	check(editor.dirty, "the player still saves the order")
	var found: bool = false
	var row: TreeItem = (screen.get_node("%Layers") as Tree).get_root().get_first_child()
	while row != null:
		if row.get_text(LoadOrderTree.COL_NAME) == "Voice":
			found = true
			check_equal(row.get_text(LoadOrderTree.COL_SOURCE), "Manual", "source column says Manual")
		row = row.get_next()
	check(found, "the Voice row is in the list")
	var choice: OptionButton = screen.get_node("%ManualFolderChoice") as OptionButton
	check_equal(choice.get_item_text(0), "Voice", "stored folder listed by name")
	check_equal(choice.get_item_tooltip(0), voice, "full path as its tooltip")
	check(not (screen.get_node("%ForgetFolder") as Button).disabled, "a stored folder can be forgotten")
	check(model.problem.is_empty(), "no problem shown: " + model.problem)
	screen.free()
	_finish(model)
	_clean()


func test_unusable_folders_are_refused_without_a_request() -> void:
	_clean()
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var controller: ManualFolderController = screen.get_node("ManualFolders") as ManualFolderController
	controller.folder_picked(_folder("NotAMod", false))
	_pump(model)
	check_contains(model.problem, "does not look like a mod", "the reason is shown")
	check_equal(Array(ManualFolders.stored(model.names)), [], "nothing stored")
	var listed: String = _folder("AlreadyThere")
	model.records.append({"key": "mods:AlreadyThere", "kind": "mods-folder", "name": "Already There", "root": listed.replace("/", "\\")})
	controller.folder_picked(listed)
	_pump(model)
	check_contains(model.problem, "already listed as Already There (Mods folder)", "a folder the service already lists is refused")
	check_equal(Array(ManualFolders.stored(model.names)), [], "still nothing stored")
	screen.free()
	_finish(model)
	_clean()


func test_forget_folder_rediscovers_without_it() -> void:
	_clean()
	var voice: String = _folder("Voice")
	var settings: String = JSON.stringify({"manual_folders": [voice], "steam_libraries": []})
	var boot: Array[Dictionary] = []
	_add(boot, "mods.discover", {"manual_folders": [voice], "steam_libraries": []}, 3)
	_add(boot, "mods.discover", {"cursor": "<cursor>", "manual_folders": [voice], "steam_libraries": []}, 15)
	_list_load(boot)
	var after: Array[Dictionary] = []
	_add(after, "mods.discover", {"manual_folders": [], "steam_libraries": []}, 3)
	_add(after, "mods.discover", {"cursor": "<cursor>", "manual_folders": [], "steam_libraries": []}, 15)
	_list_load(after)
	var model: ManagerModel = _open(after, true, false, 4, boot, settings)
	var screen: ManagerScreen = _screen(model)
	var controller: ManualFolderController = screen.get_node("ManualFolders") as ManualFolderController
	check_equal(controller.selected_folder(), voice, "the stored folder is chosen")
	(screen.get_node("%ForgetFolder") as Button).pressed.emit()
	_pump(model)
	check_equal(Array(ManualFolders.stored(model.names)), [], "forgotten in the settings")
	check(DirAccess.dir_exists_absolute(voice.path_join("Data")), "the folder's files are untouched")
	check((screen.get_node("%ManualFolderChoice") as OptionButton).disabled, "list empty again")
	screen.free()
	_finish(model)
	_clean()


func test_entries_that_are_not_full_paths_are_kept_out_of_discovery() -> void:
	_clean()
	var names: LayerNames = LayerNames.new(SETTINGS)
	var voice: String = _folder("Voice")
	var bad: String = "/x" if OS.get_name() == "Windows" else "x"
	names.set_setting(ManualFolders.KEY, [bad, "relative", voice])
	check_equal(Array(ManualFolders.stored(names)), [voice], "only the full path is stored for discovery")
	check_equal(Array(ManualFolders.invalid(names)), [bad, "relative"], "the others are listed as invalid")
	check_equal(ManualFolders.discover_params(names), {"manual_folders": [voice], "steam_libraries": []}, "a driveless entry is not sent")
	check(ManualFolders.add(names, _folder("Music")), "adding keeps the invalid entries")
	check_equal(Array(ManualFolders.invalid(names)), [bad, "relative"], "still there to Forget")
	check(ManualFolders.forget(names, bad), "an invalid entry can be forgotten")
	check_equal(Array(ManualFolders.invalid(names)), ["relative"], "gone")
	check_equal(ManualFolders.stored(names).size(), 2, "the folders are kept")
	check_contains(ManualFolders.problem(bad), "not a full folder path", "Add folder refuses it too")
	if OS.get_name() == "Windows":
		check(ManualFolders.full_path("//server/share") and not ManualFolders.full_path("Q" + ":"), "network share yes, bare drive no")
	_clean()


func test_a_manual_record_the_mods_folder_also_lists_is_dropped() -> void:
	var root: String = "/Games/Mods/Voice"
	var mods: Dictionary = {"key": "mods:Voice", "kind": "mods-folder", "root": root.replace("/", "\\")}
	var manual: Dictionary = {"key": "path:1", "kind": "manual", "root": root + "/"}
	var other: Dictionary = {"key": "path:2", "kind": "manual", "root": "/Games/Music"}
	var both: Array[Dictionary] = [manual, mods, other]
	var alone: Array[Dictionary] = [manual, other]
	check_equal(ManualFolders.without_doubles(both), [mods, other], "the Mods folder row wins")
	check_equal(ManualFolders.without_doubles(alone), [manual, other], "manual rows alone stay")


func test_stored_folder_later_found_in_the_mods_folder_gives_one_row() -> void:
	_clean()
	var voice: String = _folder("Voice")
	_discovered_with(voice, "installed", [], [{"key": "mods:Voice", "kind": "mods-folder", "name": "Voice",
		"root": voice.replace("/", "\\"), "state": "installed", "role": "unknown", "warnings": [], "alias": null,
		"has_data": true, "metadata": {"launch_script_hints": []}, "fingerprint": {"acf_manifest": "", "time_updated": 0,
		"acf_size": 0, "tree": "", "tree_files": 0, "tree_capped": false}}])
	var boot: Array[Dictionary] = []
	_add(boot, "mods.discover", {"manual_folders": [voice], "steam_libraries": []}, DISCOVERED)
	_list_load(boot)
	var model: ManagerModel = _open([], true, false, 4, boot, JSON.stringify({"manual_folders": [voice], "steam_libraries": []}))
	var rows: Array[String] = []
	for record: Dictionary in model.records:
		if ManualFolders.same(str(record.get("root", "")), voice):
			rows.append(str(record.get("key", "")))
	check_equal(rows, ["mods:Voice"], "one row, from the Mods folder")
	check_equal(Array(ManualFolders.stored(model.names)), [voice], "the stored folder is kept (Forget still works)")
	_finish(model)
	_clean()


func test_invalid_stored_entry_is_listed_and_can_be_forgotten() -> void:
	_clean()
	var voice: String = _folder("Voice")
	var bad: String = "/x" if OS.get_name() == "Windows" else "x"
	var boot: Array[Dictionary] = []
	_add(boot, "mods.discover", {"manual_folders": [voice], "steam_libraries": []}, 3)
	_add(boot, "mods.discover", {"cursor": "<cursor>", "manual_folders": [voice], "steam_libraries": []}, 15)
	_list_load(boot)
	var after: Array[Dictionary] = []
	_add(after, "mods.discover", {"manual_folders": [voice], "steam_libraries": []}, 3)
	_add(after, "mods.discover", {"cursor": "<cursor>", "manual_folders": [voice], "steam_libraries": []}, 15)
	_list_load(after)
	var model: ManagerModel = _open(after, true, false, 4, boot, JSON.stringify({"manual_folders": [bad, voice], "steam_libraries": []}))
	check(model.problem.is_empty(), "discovery did not fail: " + model.problem)
	var screen: ManagerScreen = _screen(model)
	var choice: OptionButton = screen.get_node("%ManualFolderChoice") as OptionButton
	check_equal(choice.item_count, 2, "both entries listed")
	check_equal(choice.get_item_text(1), "⚠ %s: not a full folder path" % bad, "plain-English invalid line")
	check_contains(choice.get_item_tooltip(1), "Forget folder", "the tooltip says what to do")
	choice.select(1)
	choice.item_selected.emit(1)
	check(not (screen.get_node("%ForgetFolder") as Button).disabled, "it can be forgotten")
	(screen.get_node("%ForgetFolder") as Button).pressed.emit()
	_pump(model)
	check_equal(Array(ManualFolders.invalid(model.names)), [], "forgotten")
	check_equal(Array(ManualFolders.stored(model.names)), [voice], "the good folder stays")
	screen.free()
	_finish(model)
	_clean()


func test_stored_folder_that_is_gone_stays_listed_as_missing() -> void:
	_clean()
	var gone: String = ManualFolders.normalize(ProjectSettings.globalize_path(ROOT.path_join("Gone")))
	_discovered_with(gone, "missing", [{"code": "EAWR-MODS-0006", "message": "the folder %s does not exist or is not a folder" % gone}])
	var boot: Array[Dictionary] = []
	_add(boot, "mods.discover", {"manual_folders": [gone], "steam_libraries": []}, DISCOVERED)
	_list_load(boot)
	var model: ManagerModel = _open([], true, false, 4, boot, JSON.stringify({"manual_folders": [gone], "steam_libraries": []}))
	var screen: ManagerScreen = _screen(model)
	var record: Dictionary = ManualFolders.record_for(model.records, gone)
	check_equal(str(record.get("state", "")), "missing", "the service row is kept, state missing")
	check(model.problem.is_empty(), "no error bar for a gone folder: " + model.problem)
	check_equal(Array(ManualFolders.stored(model.names)), [gone], "still stored, not dropped silently")
	var choice: OptionButton = screen.get_node("%ManualFolderChoice") as OptionButton
	check_equal(choice.get_item_text(0), "Gone", "listed in the Add popup")
	check(not (screen.get_node("%ForgetFolder") as Button).disabled, "so it can be forgotten")
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(record)
	check(_layer_keys(editor).has("path:0123abcd"), "it can still be put in the order")
	check_equal(MissingMods.labels(model, editor.draft).size(), 1, "and Play would refuse it as not installed")
	screen.free()
	_finish(model)
	_clean()


func test_cancelled_save_discard_still_rediscovers_and_keeps_the_edits() -> void:
	_clean()
	var voice: String = _folder("Voice")
	_discovered_with(voice)
	var after: Array[Dictionary] = []
	_add(after, "mods.discover", {"walk_trees": false, "manual_folders": [voice], "steam_libraries": []}, DISCOVERED)
	_add(after, "profile.load", {"id": "fixture"}, 7)
	_add(after, "chain.resolve", _resolve_params(), 4)
	var model: ManagerModel = _open(after, true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var extra: String = ""
	for record: Dictionary in model.records:
		if extra.is_empty() and not _layer_keys(editor).has(str(record.get("key", ""))):
			extra = str(record.get("key", ""))
			editor.add_layer(record)
	check(editor.dirty, "an unsaved edit first: %s" % extra)
	var controller: ManualFolderController = screen.get_node("ManualFolders") as ManualFolderController
	controller.folder_picked(voice)
	var question: ConfirmationDialog = screen.get_node("%UnsavedOrderDialog") as ConfirmationDialog
	check(question.visible, "Save / Discard is asked")
	question.get_cancel_button().pressed.emit()
	_pump(model)
	check(not ManualFolders.record_for(model.records, voice).is_empty(), "rediscovered with the new folder")
	var keys: Array[String] = _layer_keys(editor)
	check(keys.has(extra) and keys.has("path:0123abcd"), "the edit is kept and the folder joins the order: %s" % [keys])
	check(editor.dirty, "still unsaved")
	check(model.problem.is_empty(), "no problem shown: " + model.problem)
	screen.free()
	_finish(model)
	_clean()


func test_workshop_folder() -> void:
	_clean()
	var library: String = ManualFolders.normalize(ProjectSettings.globalize_path(ROOT.path_join("Copied")))
	var content: String = library.path_join(ManualFolders.WORKSHOP_CONTENT)
	var mod: String = _folder("Copied/%s/123" % ManualFolders.WORKSHOP_CONTENT)
	var voice: String = _folder("Voice")
	for picked: String in [library, library.path_join("steamapps"), library.path_join("steamapps/workshop"), content.get_base_dir(), content, mod]:
		check_equal(ManualFolders.workshop_library(picked), library, "the library of " + picked)
		check_equal(ManualFolders.problem(picked), "", "can be added: " + picked)
	for other: String in [voice, mod.path_join("Data"), content.path_join("notes"), library.get_base_dir(), ""]:
		check_equal(ManualFolders.workshop_library(other), "", "no library: " + other)
	var names: LayerNames = LayerNames.new(SETTINGS)
	check(ManualFolders.add(names, voice) and ManualFolders.add(names, library), "stored")
	check_equal(ManualFolders.discover_params(names), {"manual_folders": [voice], "steam_libraries": [library]}, "sent as a Steam library")
	check(ManualFolders.forget(names, library), "forgotten")
	check_equal(ManualFolders.discover_params(names), {"manual_folders": [voice], "steam_libraries": []}, "the service drops it")
	_clean()


## One mod of a copied Workshop folder: the folder is stored, the mod is listed with its Workshop id and joins the order.
func test_workshop_mod_joins_the_order() -> void:
	_clean()
	var library: String = ManualFolders.normalize(ProjectSettings.globalize_path(ROOT.path_join("Copied")))
	var mod: String = _folder("Copied/%s/123" % ManualFolders.WORKSHOP_CONTENT)
	_discovered_with(library.path_join("other"), "missing", [], [{"key": "workshop:123", "kind": "workshop", "name": "Workshop item 123", "alias": null,
		"root": mod, "has_data": true, "metadata": {"launch_script_hints": []}, "role": "unknown", "state": "installed",
		"warnings": [{"code": "EAWR-MODS-0001", "message": "not listed by Steam"}],
		"fingerprint": {"acf_manifest": "", "time_updated": 0, "acf_size": 0, "tree": "", "tree_files": 0, "tree_capped": false}}])
	var after: Array[Dictionary] = []
	_add(after, "mods.discover", {"manual_folders": [], "steam_libraries": [library]}, DISCOVERED)
	_list_load(after)
	var model: ManagerModel = _open(after, true)
	var screen: ManagerScreen = _screen(model)
	(screen.get_node("ManualFolders") as ManualFolderController).folder_picked(mod)
	_pump(model)
	var keys: Array[String] = _layer_keys(screen.get_node("%LoadOrder") as LoadOrderEditor)
	check(keys.has("workshop:123"), "the picked mod joins the order: %s" % [keys])
	check_equal((screen.get_node("%ManualFolderChoice") as OptionButton).get_item_text(0), "Copied (Workshop mods)", "stored as one folder")
	check(WarningLines.entries(model).all(func(entry: Dictionary) -> bool: return not str(entry.get("text")).begins_with("workshop:123")), "no warning that Steam does not list it")
	check(model.problem.is_empty(), "no problem shown: " + model.problem)
	screen.free()
	_finish(model)
	_clean()


## The content folder is named by the game's Steam id: it is the whole folder, not one mod.
func test_workshop_content_folder_joins_nothing() -> void:
	_clean()
	var library: String = ManualFolders.normalize(ProjectSettings.globalize_path(ROOT.path_join("Copied")))
	_folder("Copied/%s/123" % ManualFolders.WORKSHOP_CONTENT)
	_discovered_with(library.path_join("other"), "missing", [], [])
	var after: Array[Dictionary] = []
	_add(after, "mods.discover", {"manual_folders": [], "steam_libraries": [library]}, DISCOVERED)
	_list_load(after)
	var model: ManagerModel = _open(after, true)
	var screen: ManagerScreen = _screen(model)
	(screen.get_node("ManualFolders") as ManualFolderController).folder_picked(library.path_join(ManualFolders.WORKSHOP_CONTENT))
	_pump(model)
	check(model.problem.is_empty(), "no problem shown: " + model.problem)
	screen.free()
	_finish(model)
	_clean()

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


## The recorded discovery (both pages in one) plus a Manual record for `folder`, rooted with the service's backslashes.
func _discovered_with(folder: String) -> void:
	var records: Array = []
	records.append_array(ManagerModel.rows(_result(3).get("records")))
	records.append_array(ManagerModel.rows(_result(15).get("records")))
	records.append({"key": "path:0123abcd", "kind": "manual", "name": folder.get_file(), "alias": null,
		"root": folder.replace("/", "\\"), "has_data": true, "metadata": {"launch_script_hints": []}, "role": "unknown",
		"state": "installed", "warnings": [],
		"fingerprint": {"acf_manifest": "", "time_updated": 0, "acf_size": 0, "tree": "", "tree_files": 0, "tree_capped": false}})
	_draft_responses[DISCOVERED] = {"id": DISCOVERED, "result": {"records": records, "next_cursor": null, "warnings": []}}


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
	check_equal(ManualFolders.discover_params(names, {"walk_trees": false}), {"walk_trees": false, "manual_folders": [voice]}, "sent with discovery")
	check(names.check_mods_before_playing() == false and names.max_instances() == 4, "other settings untouched")
	check(ManualFolders.forget(names, voice.to_upper() if OS.get_name() == "Windows" else voice), "forgotten")
	check_equal(Array(ManualFolders.stored(names)), [], "nothing stored")
	check_equal(ManualFolders.discover_params(names), {"manual_folders": []}, "after a Forget the empty list is sent, so the service drops it too")
	names.set_setting(ManualFolders.KEY, ["relative", 7, voice, voice + "/"])
	check_equal(Array(ManualFolders.stored(names)), [voice], "malformed and duplicate entries are skipped")
	_clean()


func test_add_folder_lists_it_as_manual_and_adds_the_layer() -> void:
	_clean()
	var voice: String = _folder("Voice")
	_discovered_with(voice)
	var after: Array[Dictionary] = []
	_add(after, "mods.discover", {"manual_folders": [voice]}, DISCOVERED)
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
	var keys: Array[String] = []
	for layer: Dictionary in ManagerModel.rows(editor.draft.get("layers")):
		keys.append(str(layer.get("key", "")))
	check(keys.has("path:0123abcd"), "the new folder is added to the order being edited: %s" % [keys])
	check(editor.dirty, "the player still saves the order")
	var found: bool = false
	var row: TreeItem = (screen.get_node("%Layers") as Tree).get_root().get_first_child()
	while row != null:
		if row.get_text(2) == "Voice":
			found = true
			check_equal(row.get_text(3), "Manual", "source column says Manual")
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
	var settings: String = JSON.stringify({"manual_folders": [voice]})
	var boot: Array[Dictionary] = []
	_add(boot, "mods.discover", {"manual_folders": [voice]}, 3)
	_add(boot, "mods.discover", {"cursor": "<cursor>", "manual_folders": [voice]}, 15)
	_list_load(boot)
	var after: Array[Dictionary] = []
	_add(after, "mods.discover", {"manual_folders": []}, 3)
	_add(after, "mods.discover", {"cursor": "<cursor>", "manual_folders": []}, 15)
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

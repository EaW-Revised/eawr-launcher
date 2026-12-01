extends ManagerTestCase
## The display-name rule, local renames and their isolation from the service.

const SETTINGS: String = "user://test-layer-names-unit.json"
const REMAKE: String = "Empire at War: Remake 4.0 – [OFFICIAL]"


func _names() -> LayerNames:
	DirAccess.remove_absolute(SETTINGS)
	return LayerNames.new(SETTINGS)


func test_name_rule_order_each_fallback_level() -> void:
	var names: LayerNames = _names()
	var key: String = "workshop:1770851727"
	check_equal(names.display(key, "Modinfo Name"), "Modinfo Name", "modinfo name beats known-chains")
	check_equal(names.display(key, "Workshop item 1770851727"), REMAKE, "service fallback text yields to known-chains")
	check_equal(names.display(key), REMAKE, "no service name uses known-chains")
	names.cached_titles = {"999": "Steam Title", "1770851727": "Cached"}
	check_equal(names.display("workshop:999"), "Steam Title", "cached title hook beats the id fallback")
	check_equal(names.display(key), REMAKE, "known-chains beats the cached title")
	check_equal(names.display("workshop:555"), "Workshop item 555", "id fallback")
	check_equal(names.display("mods:Local", "Local Mod"), "Local Mod", "non-workshop keeps service name")
	check_equal(names.display("mods:Local"), "Local", "non-workshop without a name shows its folder name, not its key (#98)")
	check(names.rename(key, "  My Remake  "), "rename stored")
	check_equal(names.display(key, "Modinfo Name"), "My Remake", "player rename wins over everything")
	check(names.reset(key), "reset stored")
	check_equal(names.display(key, "Modinfo Name"), "Modinfo Name", "reset returns to modinfo name")


func test_shipped_known_chains_name_owner_items() -> void:
	var names: LayerNames = _names()
	for id: String in ["1145741406", "2191440256", "3689306867", "1770851727", "2794270450", "3229239424"]:
		check(not names.display("workshop:" + id).begins_with("Workshop item"), "known name for " + id)


## The settings file is JSON, so a stored 6 parses as 6.0; it must not fall back to the default of 4.
func test_max_instances_reads_a_json_number() -> void:
	var file: FileAccess = FileAccess.open(SETTINGS, FileAccess.WRITE)
	file.store_string('{"max_instances": 6}')
	file.close()
	check_equal(LayerNames.new(SETTINGS).max_instances(), 6, "stored whole number")
	DirAccess.remove_absolute(SETTINGS)


func test_rename_persists_and_keeps_other_settings() -> void:
	var names: LayerNames = _names()
	var file: FileAccess = FileAccess.open(SETTINGS, FileAccess.WRITE)
	file.store_string('{"other": 7}')
	file.close()
	names = LayerNames.new(SETTINGS)
	check(names.rename("workshop:42", "Local Name"), "saved")
	var restarted: LayerNames = LayerNames.new(SETTINGS)
	check_equal(restarted.display("workshop:42", "Workshop item 42"), "Local Name", "rename survives restart")
	check(restarted.has_rename("workshop:42"), "has_rename after restart")
	var document: Dictionary = ManagerModel.object(JSON.parse_string(FileAccess.get_file_as_string(SETTINGS)))
	check_equal(int(str(document.get("other"))), 7, "unrelated settings preserved")
	check(restarted.rename("workshop:42", ""), "empty name resets")
	check_equal(LayerNames.new(SETTINGS).display("workshop:42"), "Workshop item 42", "reset persists")
	DirAccess.remove_absolute(SETTINGS)


func test_screen_uses_one_rule_and_rename_never_reaches_service() -> void:
	var model: ManagerModel = _open([], true)
	model.records.append({"key": "workshop:1770851727", "name": "Workshop item 1770851727", "root": "w1", "role": "playable", "kind": "workshop"})
	model.records.append({"key": "workshop:777", "name": "Workshop item 777", "root": "w2", "role": "playable", "kind": "workshop"})
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	var choice: OptionButton = screen.get_node("%AddLayerChoice") as OptionButton
	var texts: PackedStringArray = PackedStringArray()
	for index: int in choice.item_count:
		texts.append(choice.get_item_text(index))
	check(texts.has(REMAKE), "Add dropdown shows the known-chains name")
	check(texts.has("Workshop item 777"), "Add dropdown falls back to the id")
	check(model.suggestions().any(func(item: Dictionary) -> bool: return item["label"] == REMAKE), "suggested rows use the rule")
	editor.add_layer(model.records[model.records.size() - 2])
	check_equal(tree.get_root().get_child(1).get_text(LoadOrderTree.COL_NAME).trim_suffix(" ⚠"), REMAKE, "layer list uses the rule")
	var rename: Button = screen.get_node("%RenameLayer") as Button
	var reset: Button = screen.get_node("%ResetLayerName") as Button
	check(not rename.disabled, "Rename reachable for the selected layer")
	check(reset.disabled, "Reset name disabled without a rename")
	editor.begin_rename()
	(screen.get_node("%LayerNameInput") as LineEdit).text = "Remake (mine)"
	editor.confirm_rename()
	check_equal(tree.get_root().get_child(1).get_text(LoadOrderTree.COL_NAME).trim_suffix(" ⚠"), "Remake (mine)", "renamed layer shows the local name")
	check(not reset.disabled, "Reset name enabled after rename")
	check_equal(model.label_for_key("workshop:1770851727"), "Remake (mine)", "banner label uses the local name, without the key (#98)")
	check_equal(ManagerModel.rows(editor.draft["layers"])[1], {"key": "workshop:1770851727", "root": "w1"}, "profile layer carries ids only")
	editor.reset_name()
	check_equal(tree.get_root().get_child(1).get_text(LoadOrderTree.COL_NAME).trim_suffix(" ⚠"), REMAKE, "Reset name restores the fallback")
	screen.free()
	_finish(model)


func test_profile_names_never_carry_a_display_name() -> void:
	var model: ManagerModel = _open([], true)
	model.records.append({"key": "workshop:1770851727", "name": "Workshop item 1770851727", "alias": "remake", "root": "w1", "role": "playable", "kind": "workshop"})
	model.names.rename("workshop:1770851727", "Mine")
	var found: bool = false
	for item: Dictionary in model.suggestions():
		if item["leaf"] == "workshop:1770851727":
			found = true
			check_equal(item["name"], "remake", "profile name stays the service alias")
			check_equal(item["label"], "Mine", "label carries the display name")
		check(str(item["name"]) != "Mine" and str(item["name"]) != REMAKE, "no rename or known-chains name becomes a profile name")
	check(found, "suggestion present")
	_finish(model)


func test_rename_dialog_prefills_only_existing_rename() -> void:
	var model: ManagerModel = _open([], true)
	model.records.append({"key": "workshop:1770851727", "name": "Workshop item 1770851727", "root": "w1", "role": "playable", "kind": "workshop"})
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var input: LineEdit = screen.get_node("%LayerNameInput") as LineEdit
	editor.add_layer(model.records[model.records.size() - 1])
	editor.begin_rename()
	check_equal(input.text, "", "no prefill without a rename")
	check_equal(input.placeholder_text, REMAKE, "placeholder shows the current name")
	editor.confirm_rename()
	check(not model.names.has_rename("workshop:1770851727"), "empty confirm stores nothing")
	input.text = "Mine"
	editor.confirm_rename()
	editor.begin_rename()
	check_equal(input.text, "Mine", "existing rename is prefilled")
	editor.confirm_rename()
	check_equal(model.names.rename_of("workshop:1770851727"), "Mine", "unchanged confirm keeps the rename")
	screen.free()
	_finish(model)


func test_failed_save_rolls_back_rename() -> void:
	DirAccess.remove_absolute(SETTINGS)
	var names: LayerNames = LayerNames.new("user://absent-dir/names.json")
	check(not names.rename("workshop:42", "Nope"), "save fails")
	check(not names.has_rename("workshop:42"), "failed rename is rolled back")


func test_service_steamdata_title_precedes_known_cache_and_rename_precedes_title() -> void:
	var settings: String = "user://test-small-backlog-names.json"
	DirAccess.remove_absolute(settings)
	var names: LayerNames = LayerNames.new(settings)
	var key: String = "workshop:1770851727"
	names.cached_titles = {"1770851727": "Cached Steam title"}
	check_equal(names.display(key, "Service steamdata title"), "Service steamdata title", "resolved local title beats known/cache")
	check(names.rename(key, "Player name"), "rename saved")
	check_equal(names.display(key, "Service steamdata title"), "Player name", "rename has highest precedence")
	DirAccess.remove_absolute(settings)

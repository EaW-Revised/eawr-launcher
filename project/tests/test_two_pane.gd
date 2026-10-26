extends OrderTestCase
## Synthetic interchange and two-pane interaction coverage; no network or installed mod files.


func test_modlist_round_trip_priority_flags_and_separators() -> void:
	var layers: Array[Dictionary] = [
		{"key": "workshop:123", "root": "<fixture>/123", "enabled": true, "unmanaged": false},
		{"key": "mods:Base", "root": "<fixture>/Base", "enabled": false, "unmanaged": false},
		{"key": "mods:Loose", "root": "<fixture>/Loose", "enabled": true, "unmanaged": true}]
	var separators: Array[Dictionary] = [{"before": 0, "label": "High"}, {"before": 2, "label": "Loose"}]
	var encoded: String = ModlistFormat.encode(layers, separators)
	check_contains(encoded, "+123\n-Base\n", "highest priority remains first; explicit disabled row")
	check_contains(encoded, "*Loose", "unmanaged marker")
	var parsed: Dictionary = ModlistFormat.decode(encoded, layers)
	check_equal(parsed["layers"], layers, "export/import retains order and flags")
	check_equal(parsed["separators"], separators, "separator positions and labels round trip")
	check_equal(parsed["unknown"], PackedStringArray(), "own export resolves exactly")
	check_equal(ManagerListState.active_layers({"layers": layers}), [{"key": "workshop:123", "root": "<fixture>/123"}], "disabled/unmanaged never enter active profile")


func test_unknown_ambiguous_duplicate_and_invalid_lines_are_reported() -> void:
	var records: Array[Dictionary] = [
		{"key": "mods:A", "root": "<fixture>/one/Same"}, {"key": "manual:B", "root": "<fixture>/two/Same"}]
	var parsed: Dictionary = ModlistFormat.decode("+Same\n+Missing\n+mods:A\n-mods:A\nbad\n", records)
	var unknown: PackedStringArray = parsed["unknown"]
	check_equal(unknown.size(), 4, "all problematic lines reported")
	check_contains(unknown[0], "ambiguous", "folder collision never guessed")
	check_contains(unknown[1], "unknown", "unknown item shown")
	check_contains(unknown[2], "duplicate", "duplicate does not duplicate active layer")
	check_contains(unknown[3], "invalid", "bad prefix reported")
	check_equal(ManagerState.rows(parsed["layers"]).size(), 1, "only exact key matches")


func test_multi_move_preserves_relative_order() -> void:
	var layers: Array[Dictionary] = [{"key": "A"}, {"key": "B"}, {"key": "C"}, {"key": "D"}]
	check_equal(ModlistFormat.move(layers, PackedInt32Array([0, 2]), 4), [{"key": "B"}, {"key": "D"}, {"key": "A"}, {"key": "C"}], "drag selected block to end")
	check_equal(ModlistFormat.move(layers, PackedInt32Array([1, 3]), 0), [{"key": "B"}, {"key": "D"}, {"key": "A"}, {"key": "C"}], "drag selected block to beginning")
	check_equal(LoadOrderTree.drop_index(0, 3, true), 3, "drag below last maps to final slot")


func test_profile_is_authority_over_sidecar_active_state_and_order() -> void:
	var profile: Dictionary = {"id": "test", "layers": [{"key": "C"}, {"key": "A"}, {"key": "New"}]}
	var saved: Dictionary = {"entries": [{"key": "A", "enabled": false}, {"key": "Removed", "enabled": true}, {"key": "C", "enabled": true}],
		"separators": [{"before": 0, "label": "Group"}], "collapsed": {"0": true}}
	var restored: Dictionary = ManagerListState.reconcile(profile, saved)
	check_equal(ManagerListState.active_layers(restored), profile["layers"], "profile wins active membership and order; newly present rows enabled")
	var entries: Array[Dictionary] = ManagerState.rows(restored["layers"])
	for entry: Dictionary in entries:
		if entry.get("key") == "Removed":
			check_equal(entry.get("enabled"), false, "sidecar row absent from profile becomes disabled")
	check_equal(restored["collapsed"], saved["collapsed"], "collapse state retained")
	check_equal(restored["separators"], saved["separators"], "sidecar separators retained")


func test_sidecar_writes_only_manager_state_and_deletes() -> void:
	var state: ManagerListState = ManagerListState.new()
	state.directory = "user://test-modlists-" + str(Time.get_ticks_usec())
	var profile: Dictionary = {"id": "../../unsafe", "layers": [{"key": "A", "enabled": true}, {"key": "B", "enabled": false}], "separators": []}
	var active: Array[Dictionary] = ManagerListState.active_layers(profile)
	check_equal(state.write(profile, active), OK, "manager sidecar saved")
	check_equal(ManagerState.rows(state.read({"id": profile["id"], "layers": active})["layers"]).size(), 2, "disabled row restored")
	check(not state.file_path(str(profile["id"])).contains(".."), "untrusted profile id cannot escape directory")
	check_equal(state.remove(str(profile["id"])), OK, "profile deletion removes its sidecar")
	check(not FileAccess.file_exists(state.file_path(str(profile["id"]))), "sidecar removed")
	DirAccess.remove_absolute(state.directory)


func test_panes_tabs_filter_import_and_priority() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var tabs: TabContainer = screen.get_node("%Details") as TabContainer
	check_equal(tabs.get_tab_count(), 4, "Details, Load check, Conflicts and Files")
	check_equal(tabs.get_tab_title(0), "Details", "first tab details")
	check_equal(tabs.get_tab_title(1), "Load check", "diagnostic controls moved to tab")
	for index: int in tabs.get_tab_count():
		tabs.current_tab = index
		check_equal(tabs.current_tab, index, "all tabs selectable")
	tabs.current_tab = 0
	var picker: OptionButton = screen.get_node("%ProfilePicker") as OptionButton
	check_equal(picker.item_count, model.profiles.size(), "toolbar profile picker")
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(model.records[1])
	var tree: Tree = screen.get_node("%Layers") as Tree
	check_equal(tree.get_root().get_child(0).get_text(0), "2", "strongest row has highest number")
	var before: Dictionary = editor.draft.duplicate(true)
	editor.extras.import_text("+Unknown\n")
	check_equal(editor.draft, before, "unknown import applies nothing")
	check_contains(model.banner, "Unknown", "unknown line listed for player")
	var filter: LineEdit = screen.get_node("%Filter") as LineEdit
	filter.text = "no matching layer"
	filter.text_changed.emit(filter.text)
	check(not tree.get_root().get_child(0).visible, "filter hides nonmatches")
	filter.text = ""
	filter.text_changed.emit("")
	check(tree.get_root().get_child(0).visible, "clearing filter restores rows")
	screen.free()
	_finish(model)

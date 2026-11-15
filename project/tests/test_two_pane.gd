extends OrderTestCase
## Synthetic interchange and two-pane interaction coverage; no network or installed mod files.


func test_modlist_round_trip_priority_flags_and_separators() -> void:
	var layers: Array[Dictionary] = [
		{"key": "workshop:123", "root": "<fixture>/123", "enabled": true, "unmanaged": false},
		{"key": "mods:Base", "root": "<fixture>/Base", "enabled": false, "unmanaged": false},
		{"key": "mods:Loose", "root": "<fixture>/Loose", "enabled": false, "unmanaged": true}]
	var separators: Array[Dictionary] = [{"before": 0, "label": "High"}, {"before": 2, "label": "Loose"}]
	var encoded: String = ModlistFormat.encode(layers, separators)
	check_contains(encoded, "+123\n-Base\n", "highest priority remains first; explicit disabled row")
	check_contains(encoded, "*Loose", "unmanaged marker")
	var parsed: Dictionary = ModlistFormat.decode(encoded, layers)
	check_equal(parsed["layers"], layers, "export/import retains order and flags")
	var parsed_groups: Array[Dictionary] = ManagerState.rows(parsed["separators"])
	for index: int in separators.size():
		check_equal(parsed_groups[index].get("before"), separators[index]["before"], "separator position round trips")
		check_equal(parsed_groups[index].get("label"), separators[index]["label"], "separator label round trips")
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
	var restored_group: Dictionary = ManagerState.rows(restored["separators"])[0]
	check_equal(ManagerState.object(restored["collapsed"]).get(restored_group["id"]), true, "legacy collapse index migrates to stable ID")
	check_equal(restored_group.get("label"), "Group", "sidecar separator retained")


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
	check_equal(tabs.get_tab_count(), 6, "Details, Load check, Launch, Conflicts, Files and Records")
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


func test_right_panel_is_never_narrower_than_the_left() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var left: Control = screen.get_node("%LoadOrder") as Control
	var right: Control = screen.get_node("%Details") as Control
	check(right.size_flags_stretch_ratio >= left.size_flags_stretch_ratio, "right panel's share is the larger one or equal")
	var row: Container = screen.get_node("%ProfilesAndPlay") as Container
	row.visible = true
	# Below about 920 px the left panel's own minimum content width (its button row) is wider than its share.
	for width: int in [1000, 1200, 1920, 3000]:
		row.size = Vector2(width, 700)
		row.notification(Container.NOTIFICATION_SORT_CHILDREN)
		check(right.size.x >= left.size.x, "right panel at least as wide as the left at %d px (%d vs %d)" % [width, right.size.x, left.size.x])
	screen.free()
	_finish(model)


func test_multi_selection_steps_and_collapsed_separator_filter() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(model.records[1])
	editor.add_layer({"key": "mods:Third", "root": "<fixture>/Third"})
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	tree.deselect_all()
	tree.get_root().get_child(0).select(0)
	tree.get_root().get_child(1).select(0)
	editor._selection_changed()
	editor.step(1)
	check_equal(ManagerState.rows(editor.draft["layers"])[0]["key"], "mods:Third", "selected block steps below adjacent layer")
	check_equal(editor.selected_indices().size(), 2, "multi-selection survives moving")
	var label: LineEdit = screen.get_node("%SeparatorLabel") as LineEdit
	label.text = "Group"
	editor._selected = 0
	editor.add_separator()
	tree.deselect_all()
	tree.get_root().get_child(0).select(0)
	editor.extras._context_action(4)
	check(not tree.get_root().get_child(1).visible, "collapsed separator hides its group")
	var filter: LineEdit = screen.get_node("%Filter") as LineEdit
	filter.text = "Third"
	editor.extras.apply_filter()
	check(tree.get_root().get_child(1).visible, "filter reveals matching rows inside collapsed group")
	var group_id: String = str(ManagerState.rows(editor.draft["separators"])[0]["id"])
	check_equal(ManagerState.object(editor.draft.get("collapsed")).get(group_id), true, "collapse state is keyed by separator ID")
	screen.free()
	_finish(model)


func test_hundreds_of_rows_use_native_items_without_per_row_controls() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	var child_controls: int = tree.get_child_count()
	var layers: Array[Dictionary] = []
	for index: int in 500:
		layers.append({"key": "mods:Synthetic%s" % index})
	editor.draft["layers"] = layers
	editor.render()
	check_equal(tree.get_root().get_child_count(), 502, "hundreds of native items plus fixed bases")
	check_equal(tree.get_child_count(), child_controls, "row count never creates per-row scene controls")
	check_equal(tree.get_root().get_child(0).get_text(0), "500", "priority count covers large lists")
	screen.free()
	_finish(model)


func test_disabled_rows_save_active_profile_only_and_restore_on_acknowledgement() -> void:
	_disable_check()
	var saved: Dictionary = _profile()
	saved["order_source"] = "player"
	_draft_profile(saved)
	var plan: Array[Dictionary] = []
	_add(plan, "profile.save", {"profile": saved}, 5)
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	var model: ManagerModel = _open(plan, true, false, 4, _chain_bootstrap())
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(model.records[1])
	var entries: Array[Dictionary] = ManagerState.rows(editor.draft["layers"])
	entries[1]["enabled"] = false
	editor.draft["layers"] = entries
	editor._edit()
	editor.save_order()
	_pump(model)
	check_equal(model.selected, saved, "strict transcript verifies active layers only, no enable metadata")
	check(not editor.dirty, "acknowledged profile and sidecar clear dirty state")
	check_equal(ManagerState.rows(editor.draft["layers"]).size(), 2, "disabled row survives service save/reload")
	check_equal(ManagerState.rows(editor.draft["layers"])[1].get("enabled"), false, "disabled state restored")
	check_equal(editor.list_state.remove("fixture"), OK, "test sidecar cleanup")
	DirAccess.remove_absolute(editor.list_state.directory)
	screen.free()
	_finish(model)


func test_details_formats_metadata_and_parent_names_as_readable_text() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	check_equal(editor.extras._readable({"key": "mods:Parent", "reason": "declared by modinfo"}), "Parent (declared by modinfo)", "parent display name and reason on one line")
	check_equal(editor.extras._readable({"version": "1.0", "tags": ["space", "campaign"]}), "Version: 1.0\nTags: space\ncampaign", "nested metadata uses labels and lines")
	screen.free()
	_finish(model)

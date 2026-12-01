extends OrderTestCase
## Review regressions over synthetic rows and unchanged service-envelope shapes.


func test_partial_import_keeps_unlisted_rows_disabled_and_saves_only_listed_rows() -> void:
	_disable_check()
	var saved: Dictionary = _profile()
	saved["layers"] = _result(4)["layers"]
	saved["order_source"] = "player"
	_draft_profile(saved)
	var plan: Array[Dictionary] = []
	_add(plan, "profile.save", {"profile": saved}, 5)
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	var model: ManagerModel = _open(plan, true, false, 4, _chain_bootstrap())
	model.records.append({"key": "mods:Third", "root": "<fixture>/Third", "name": "Third"})
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(model.records[1])
	editor.add_layer(model.records[2])
	editor.extras.import_text("+Leaf\n+Parent\n")
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft["layers"])
	check_equal(layers.size(), 3, "unlisted layer remains visible")
	check_equal(layers[2].get("key"), "mods:Third", "unlisted rows keep their relative order at end")
	check_equal(layers[2].get("enabled"), false, "unlisted layer becomes disabled")
	check_contains(model.banner, "1 unlisted rows kept disabled", "retention count explained")
	editor.save_order()
	_pump(model)
	check_equal(model.selected, saved, "strict transcript accepts only listed active layers")
	check_equal(ManagerState.rows(editor.draft["layers"]).size(), 3, "retained disabled row survives acknowledgement")
	screen.free()
	_finish(model)


func test_copy_carries_reconciled_disabled_rows_and_group_state_after_service_ack() -> void:
	var bootstrap: Array[Dictionary] = _chain_bootstrap()
	var copied: Dictionary = _profile()
	copied["id"] = "copy"
	copied["name"] = "Copy"
	_draft_profile(copied)
	_draft_responses[6] = {"id": 6, "result": {"profiles": [{"id": "copy", "name": "Copy", "status": "ok"}], "next_cursor": null}}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": copied}, 5)
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "copy"}, 7)
	_add(plan, "chain.resolve", _resolve_params(), 4)
	var model: ManagerModel = _open(plan, true, false, 4, bootstrap)
	model.profile_id_factory = func() -> String: return "copy"
	var source: Dictionary = model.selected.duplicate(true)
	var entries: Array[Dictionary] = ManagerState.rows(source["layers"]).duplicate(true)
	entries.append({"key": "mods:Parent", "root": "<fixture>/Parent", "enabled": false})
	source["layers"] = entries
	source["separators"] = [{"id": "stable-group", "before": 0, "label": "Group"}]
	source["collapsed"] = {"stable-group": true}
	check_equal(model.profile_lists.state.write(source, ManagerState.rows(model.selected["layers"])), OK, "source sidecar exists")
	model.copy_profile("Copy")
	_pump(model)
	var restored: Dictionary = model.profile_lists.state.read(copied)
	check_equal(ManagerState.rows(restored["layers"]).size(), 2, "copy includes disabled rows")
	check_equal(ManagerState.rows(restored["layers"])[1].get("enabled"), false, "copy retains disabled state")
	check_equal(ManagerState.rows(restored["separators"])[0]["id"], "stable-group", "copy retains separator identity")
	check_equal(ManagerState.object(restored["collapsed"]).get("stable-group"), true, "copy retains collapse state")
	_finish(model)


func test_removing_first_group_does_not_shift_collapsed_identity() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(model.records[1])
	editor.add_layer({"key": "mods:Third"})
	editor.draft["separators"] = [{"id": "first", "before": 0, "label": "First"}, {"id": "second", "before": 1, "label": "Second"}, {"id": "third", "before": 2, "label": "Third"}]
	editor.draft["collapsed"] = {"first": false, "second": true, "third": false}
	editor.extras.collapsed = ManagerState.object(editor.draft["collapsed"])
	editor.render()
	editor._tree.deselect_all()
	editor._tree.get_root().get_child(0).select(LoadOrderTree.COL_NAME)
	editor.remove_separator()
	var groups: Array[Dictionary] = ManagerState.rows(editor.draft["separators"])
	check_equal(groups[0]["id"], "second", "removal preserves next group identity")
	check_equal(editor.extras.collapsed.get("second"), true, "second group remains collapsed")
	check_equal(editor.extras.collapsed.get("third"), false, "third group remains expanded")
	screen.free()
	_finish(model)


func test_real_mo2_format_fixture_and_separator_named_layer() -> void:
	# Format source (GPL-3.0-or-later), commit 4ba22f0d8b6f9e08e44008b8395cd774551b4ebe:
	# ModOrganizer2/modorganizer src/profile.cpp Profile::doWriteModlist(): prefix then name, CRLF.
	# src/modinfo.cpp ModInfo::isSeparatorName(); src/modinfoseparator.h canBeEnabled() is false.
	# The hand-written fixture contains only synthetic names; no upstream implementation is copied.
	var records: Array[Dictionary] = [{"key": "mods:Fleet", "root": "<fixture>/Fleet Pack"}, {"key": "mods:Base", "root": "<fixture>/Base Pack"}, {"key": "mods:External", "root": "<fixture>/External Pack"}]
	var fixture: String = FileAccess.get_file_as_string("res://tests/fixtures/mo2_modlist.txt")
	# The repository normalizes files to LF; exercise actual MO2 CRLF input explicitly.
	var parsed: Dictionary = ModlistFormat.decode(fixture.replace("\r\n", "\n").replace("\n", "\r\n"), records)
	check_equal(parsed["unknown"], PackedStringArray(), "hand-written MO2 format accepted")
	check_equal(ManagerState.rows(parsed["separators"])[0].get("label"), "Campaign", "disabled separator form parsed")
	var layers: Array[Dictionary] = ManagerState.rows(parsed["layers"])
	check_equal(layers[0].get("enabled"), true, "plus means enabled")
	check_equal(layers[1].get("enabled"), false, "minus means disabled")
	check_equal(layers[2].get("enabled"), false, "unmanaged is explicitly unticked")
	check_equal(layers[2].get("unmanaged"), true, "star records unmanaged state")
	var collision: Array[Dictionary] = [{"key": "mods:Palette_separator", "root": "<fixture>/Palette_separator"}]
	for name: String in ["mods:Palette_separator", "Palette_separator"]:
		var exact: Dictionary = ModlistFormat.decode("+" + name, collision)
		check_equal(ManagerState.rows(exact["layers"]).size(), 1, "exact key/folder wins over separator suffix")
		check(ManagerState.rows(exact["separators"]).is_empty(), "matched layer is never silently converted to group")


func test_corrupt_sidecar_is_visible_and_quarantined() -> void:
	var model: ManagerModel = _open([], true)
	var state: ManagerListState = model.profile_lists.state
	check_equal(DirAccess.make_dir_recursive_absolute(state.directory), OK, "scratch directory")
	var path: String = state.file_path("fixture")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{broken")
	file.close()
	var screen: ManagerScreen = _screen(model)
	check_contains(model.banner, "Corrupt manager list", "bad state is explained")
	check(FileAccess.file_exists(path + ".bad"), "bad file kept aside")
	check(not FileAccess.file_exists(path), "corrupt active sidecar removed from load path")
	check_equal(ManagerState.rows((screen.get_node("%LoadOrder") as LoadOrderEditor).draft["layers"]).size(), 1, "service active profile retained")
	screen.free()
	_finish(model)


func test_revert_clears_pending_save_and_restores_collapse_state() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	_add(plan, "chain.resolve", _resolve_params(), 4)
	var model: ManagerModel = _open(plan, true)
	var saved: Dictionary = model.selected.duplicate(true)
	saved["separators"] = [{"id": "group", "before": 0, "label": "Group"}]
	saved["collapsed"] = {"group": true}
	model.profile_lists.state.write(saved, ManagerState.rows(model.selected["layers"]))
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor._pending_save = {"id": "fixture", "layers": []}
	editor.extras.collapsed = {"group": false}
	editor.revert_order()
	_pump(model)
	check(editor._pending_save.is_empty(), "revert cannot leave a later save armed with stale sidecar")
	check_equal(editor.extras.collapsed.get("group"), true, "revert refreshes visible collapse state")
	screen.free()
	_finish(model)


func test_context_collapse_is_enabled_only_for_separators_and_unmanaged_is_unticked() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor._tree.get_root().get_child(0).select(LoadOrderTree.COL_NAME)
	editor._selection_changed()
	editor.extras.popup(Vector2.ZERO)
	check(editor.extras.menu.is_item_disabled(4), "layer context cannot collapse a group")
	editor.extras.menu.hide()
	(editor.get_node("%SeparatorLabel") as LineEdit).text = "Group"
	editor.add_separator()
	editor._tree.deselect_all()
	editor._tree.get_root().get_child(0).select(LoadOrderTree.COL_NAME)
	editor._selection_changed()
	editor.extras.popup(Vector2.ZERO)
	check(not editor.extras.menu.is_item_disabled(4), "separator context can collapse its group")
	editor.extras.menu.hide()
	var entries: Array[Dictionary] = ManagerState.rows(editor.draft["layers"])
	entries[0]["unmanaged"] = true
	entries[0]["enabled"] = true
	editor.draft["layers"] = entries
	editor.render()
	var row: TreeItem = editor._tree.get_root().get_child(1)
	check(not row.is_checked(1), "even legacy unmanaged enabled=true appears unticked")
	check_contains(row.get_tooltip_text(LoadOrderTree.COL_NAME), "unmanaged, not loaded", "unmanaged launch state explicit")
	screen.free()
	_finish(model)


func test_import_reports_replaced_groups_and_omits_zero_retention_clause() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.draft["separators"] = [{"id": "old", "before": 0, "label": "Old group"}]
	editor.draft["collapsed"] = {"old": true}
	editor.extras.import_text("+Leaf\r\n")
	check_contains(model.banner, "1 existing groups replaced with 0 imported groups", "group replacement is explicit")
	check_contains(model.banner, "collapse reset", "collapse replacement is explicit")
	check(not model.banner.contains("0 unlisted"), "no unnecessary zero-retention clause")
	screen.free()
	_finish(model)

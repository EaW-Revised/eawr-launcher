extends TestCase
## Main-window text that follows the v7 mock-up: the All installed line and the Unsaved changes line.


func test_all_installed_has_total_then_the_per_source_counts() -> void:
	var counts: Dictionary = {"workshop": 0, "mods-folder": 3, "manual": 0}
	check_equal(ManagerScreen.installed_text(counts, false), "All installed: 3 mods (Workshop 0 | Mods folder 3 | Manual 0)", "plural")
	check_equal(ManagerScreen.installed_text({"workshop": 1, "mods-folder": 0, "manual": 0}, false), "All installed: 1 mod (Workshop 1 | Mods folder 0 | Manual 0)", "singular")
	check_equal(ManagerScreen.installed_text({"workshop": 2, "mods-folder": 3, "manual": 4}, true), "All installed: 9 mods (Workshop 2 | Mods folder 3 | Manual 4) - Working...", "busy note kept")


func test_unsaved_line_clean_dirty_and_unchecked() -> void:
	var editor: LoadOrderEditor = LoadOrderEditor.new()
	editor.model = ManagerModel.new(ModsServiceClient.new())
	editor.draft = {"order_source": "manual"}
	check_equal(editor.status_text(), "Unsaved changes: none \u00b7 order checked", "clean")
	editor.dirty = true
	check_equal(editor.status_text(), "Unsaved changes: load order \u00b7 order checked", "dirty")
	editor.dirty = false
	editor.draft = {"order_source": "player"}
	check_equal(editor.status_text(), "Unsaved changes: none \u00b7 order not checked", "player order, service cannot check")
	editor.model.order_check.diagnostics = [{"code": "X"}]
	editor.draft = {"order_source": "manual"}
	check_equal(editor.status_text(), "Unsaved changes: none \u00b7 order has errors", "diagnostics")
	editor.free()

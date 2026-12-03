extends TestCase
## Main-window text that follows the v7 mock-up: the All installed line and the Unsaved changes line.


func test_all_installed_has_total_then_the_per_source_counts() -> void:
	var counts: Dictionary = {"workshop": 0, "mods-folder": 3, "manual": 0}
	check_equal(ManagerScreen.installed_text(counts, false), "All installed: 3 mods (Workshop 0 | Mods folder 3 | Manual 0)", "plural")
	check_equal(ManagerScreen.installed_text({"workshop": 1, "mods-folder": 0, "manual": 0}, false), "All installed: 1 mod (Workshop 1 | Mods folder 0 | Manual 0)", "singular")
	check_equal(ManagerScreen.installed_text({"workshop": 2, "mods-folder": 3, "manual": 4}, true), "All installed: 9 mods (Workshop 2 | Mods folder 3 | Manual 4) - Working...", "busy note kept")


func _checking_model() -> ManagerModel:
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	model.client.hello_result = {"capabilities": ["chain.check"]}
	return model


func test_dirty_line_does_not_claim_a_check() -> void:
	var model: ManagerModel = _checking_model()
	for source: String in ["player", "manual"]:
		check_equal(OrderStatusLine.text(model, {"order_source": source}, true), "Unsaved changes: load order · not checked since edit", "dirty " + source)


func test_clean_player_order_after_check_says_order_checked() -> void:
	var model: ManagerModel = _checking_model()
	var player: Dictionary = {"order_source": "player"}
	check_equal(OrderStatusLine.text(model, player, false), "Unsaved changes: none · order checked", "clean, checked")
	model.order_check.diagnostics = [{"code": "X"}]
	check_equal(OrderStatusLine.text(model, player, false), "Unsaved changes: none · order has errors", "diagnostics")


func test_clean_non_player_order_has_no_check_part() -> void:
	var model: ManagerModel = _checking_model()
	check_equal(OrderStatusLine.text(model, {"order_source": "manual"}, false), "Unsaved changes: none", "manual")
	check_equal(OrderStatusLine.text(model, {}, false), "Unsaved changes: none", "no source")
	model.order_check.diagnostics = [{"code": "X"}]
	check_equal(OrderStatusLine.text(model, {"order_source": "manual"}, false), "Unsaved changes: none", "stale diagnostics are not shown")


func test_player_order_the_service_cannot_check() -> void:
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	var player: Dictionary = {"order_source": "player"}
	check_equal(OrderStatusLine.text(model, player, false), "Unsaved changes: none · order not checked", "service cannot check")
	check_contains(OrderStatusLine.tooltip(model, player, false), "Alt+Up/Down", "the hint is the tooltip")
	check_contains(OrderStatusLine.tooltip(model, player, false), "not checked by this EAWR version", "the old note is kept in the tooltip")

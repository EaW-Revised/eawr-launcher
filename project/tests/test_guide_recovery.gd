extends ManagerTestCase


func test_guide_recovers_after_service_check_error() -> void:
	_draft_responses[20] = {"id": 20, "error": {"code": "EAWR-MODS-SVC-0001", "message": "Service check failed"}}
	var plan: Array[Dictionary] = []
	var params: Dictionary = {"layers": [{"key": "mods:New"}], "accepted_warnings": []}
	_add(plan, "chain.check", params.duplicate(true), 20)
	_add(plan, "chain.check", params.duplicate(true), 20)
	var model: ManagerModel = _open(plan, true)
	model.selected["layers"] = []
	model.guide_profile_id = str(model.selected.get("id", ""))
	model.guide_step = 2
	model.first_run = true
	var screen: ManagerScreen = _screen(model)
	var order: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	order.add_layer({"key": "mods:New", "root": "/mods/new"})
	check_equal(model.guide_step, 3, "adding the mod advances to play")
	order.save_order()
	_pump(model)
	check(model.order_check.note.is_empty(), "service failure clears the order note")
	check_contains(model.banner, "Service check failed", "service error remains visible")
	var retry: Button = screen.get_node("%GuideRetry") as Button
	var review: Button = screen.get_node("%GuideReview") as Button
	check(retry.is_visible_in_tree(), "retry is visible")
	check(review.is_visible_in_tree(), "editor recovery does not depend on a note")
	retry.pressed.emit()
	_pump(model)
	check(order.dirty and retry.is_visible_in_tree(), "a failed retry keeps the draft and recovery controls")
	review.pressed.emit()
	check(not (screen.get_node("%FirstRun") as Control).visible and order.dirty, "review retains the draft for editing or reverting")
	check((screen.get_node("%RevertOrder") as Button).is_visible_in_tree(), "revert is available in the editor")
	screen.free()
	_finish(model)

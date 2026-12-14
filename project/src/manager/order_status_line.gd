class_name OrderStatusLine
extends RefCounted
## The line under the load order, as in the v7 mock-up: "Unsaved changes: <what> · <check state>".

const HINT: String = "Drag mods, Alt+Up/Down, or controller shoulders to reorder."


static func unchecked(model: ManagerModel, draft: Dictionary, dirty: bool) -> bool:
	return not dirty and str(draft.get("order_source")) == "player" and not model.client.has_capability("chain.check")


static func text(model: ManagerModel, draft: Dictionary, dirty: bool) -> String:
	# Never claim a check that did not run: an edit resets the check, and only a player order is ever checked.
	if dirty:
		return "Unsaved changes: load order · not checked since edit"
	if str(draft.get("order_source")) != "player":
		return "Unsaved changes: none"
	var check_state: String = "order checked"
	if unchecked(model, draft, dirty):
		check_state = "order not checked"
	elif not model.order_check.diagnostics.is_empty():
		check_state = "order has errors"
	elif model.order_check.can_accept():
		check_state = "order has warnings"
	return "Unsaved changes: none · %s" % check_state


## The reorder hint (and the old "not checked by this version" sentence) moves to the line's tooltip.
static func tooltip(model: ManagerModel, draft: Dictionary, dirty: bool) -> String:
	return HINT + ("\nOrder not checked by this EAWR version." if unchecked(model, draft, dirty) else "")


## Advanced mode: why the Overwritten files column and the patch rows are empty. "" when they are showing or the service
## has no file index. The load check never starts by itself, so the line names the step the player has to take.
static func index_hint(model: ManagerModel, dirty: bool) -> String:
	var source: ServiceConflictSource = model.conflicts
	if source == null or not AdvancedMode.on(model) or not source.available() or source.ready:
		return ""
	if dirty:
		return "Overwritten files and patch rows: save the order, then run the load check."
	if model.load_check.active:
		return "Overwritten files and patch rows: the load check is running."
	return "Overwritten files and patch rows: run the load check."

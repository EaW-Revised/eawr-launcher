extends ManagerTestCase
## The mods tab's draggable divider: default look, restore, clamp, drag memory and resize (headless, no window).

const WIDTH: float = 1000.0


func _settings() -> LayerNames:
	return LayerNames.new("user://test-split-%s.json" % Crypto.new().generate_random_bytes(6).hex_encode())


func _drop(names: LayerNames) -> void:
	DirAccess.remove_absolute(names._path)


func _pane(minimum: float) -> Control:
	var pane: Control = Control.new()
	pane.custom_minimum_size = Vector2(minimum, 100.0)
	pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return pane


## (Keep the ModsSplit a test binds in a variable: the split only holds a weak link to it, as the screen does.)
## A split with a 12 px gap holding two panes, sized like the mods tab; panes and split are freed by `_free`.
func _split(width: float = WIDTH) -> VisibleSplit:
	var split: VisibleSplit = VisibleSplit.new()
	split.add_theme_constant_override("separation", 12)
	var first: Control = _pane(100.0)
	first.size_flags_stretch_ratio = 0.85
	var second: Control = _pane(ModsSplit.MIN_RIGHT)
	second.size_flags_stretch_ratio = 1.15
	split.add_child(first)
	split.add_child(second)
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(split)
	split.size = Vector2(width, 600.0)
	return split


func _free(split: VisibleSplit) -> void:
	split.free()


## The saved share, or -1 when nothing numeric is saved.
func _stored(names: LayerNames) -> float:
	var saved: Variant = names.ui_value(ModsSplit.KEY)
	if saved is float:
		var value: float = saved
		return value
	return -1.0


func _left(split: Control) -> float:
	return (split.get_child(0) as Control).size.x


func _right(split: Control) -> float:
	return (split.get_child(1) as Control).size.x


func _bind(split: VisibleSplit, names: LayerNames) -> ModsSplit:
	return ModsSplit.new(split, split.get_child(0) as Control, split.get_child(1) as Control, names)


func test_share_from_accepts_only_a_fraction() -> void:
	check_equal(ModsSplit.share_from(0.6), 0.6, "a stored share")
	check_equal(ModsSplit.share_from(null), ModsSplit.DEFAULT_SHARE, "nothing saved")
	for bad: Variant in ["wide", 0, 1, -0.2, 1.5, INF, NAN, [0.5], {"w": 3}, true]:
		check_equal(ModsSplit.share_from(bad), ModsSplit.DEFAULT_SHARE, "unusable value " + var_to_str(bad))


func test_left_width_keeps_both_panes_usable() -> void:
	check_equal(ModsSplit.left_width(0.5, 1000.0, 260.0, 330.0), 500.0, "inside the limits")
	check_equal(ModsSplit.left_width(0.05, 1000.0, 260.0, 330.0), 260.0, "left never under its minimum")
	check_equal(ModsSplit.left_width(0.95, 1000.0, 260.0, 330.0), 670.0, "right never under its minimum")
	var narrow: float = ModsSplit.left_width(0.9, 295.0, 260.0, 330.0)
	check_equal(narrow, 295.0 * 260.0 / 590.0, "too narrow for both: the minimums share it")
	check_equal(ModsSplit.left_width(0.5, 0.0, 260.0, 330.0), 0.0, "no width, no pane")


func test_default_gives_load_order_more_room() -> void:
	var names: LayerNames = _settings()
	var split: VisibleSplit = _split()
	var binder: ModsSplit = _bind(split, names)
	var available: float = _left(split) + _right(split)
	check_equal(available, WIDTH - 12.0, "the gap is the only thing between the panes")
	check(absf(_left(split) / available - 0.575) < 0.003, "default 1.15 : 0.85, got %s" % (_left(split) / available))
	check_equal(binder.share, ModsSplit.DEFAULT_SHARE, "no saved value")
	check(names.ui_value(ModsSplit.KEY) == null, "looking at it saves nothing")
	_free(split)
	_drop(names)


func test_saved_share_is_restored() -> void:
	var names: LayerNames = _settings()
	names.set_ui_value(ModsSplit.KEY, 0.6)
	var split: VisibleSplit = _split()
	var binder1: ModsSplit = _bind(split, names)
	var available: float = _left(split) + _right(split)
	check(absf(_left(split) - 0.6 * available) <= 1.0, "left is 60 percent, got %s of %s" % [_left(split), available])
	_free(split)
	_drop(names)


func test_saved_extremes_are_clamped() -> void:
	var names: LayerNames = _settings()
	for saved: float in [0.001, 0.999]:
		names.set_ui_value(ModsSplit.KEY, saved)
		var split: VisibleSplit = _split()
		var binder2: ModsSplit = _bind(split, names)
		check(_left(split) >= ModsSplit.MIN_LEFT - 0.5, "left usable for %s: %s" % [saved, _left(split)])
		check(_right(split) >= ModsSplit.MIN_RIGHT - 0.5, "right usable for %s: %s" % [saved, _right(split)])
		_free(split)
	_drop(names)


func test_malformed_saved_value_means_default() -> void:
	var names: LayerNames = _settings()
	names.set_ui_value(ModsSplit.KEY, "left")
	var split: VisibleSplit = _split()
	var binder: ModsSplit = _bind(split, names)
	check_equal(binder.share, ModsSplit.DEFAULT_SHARE, "text is not a share")
	_free(split)
	_drop(names)


func test_drag_is_saved_and_comes_back() -> void:
	var names: LayerNames = _settings()
	var split: VisibleSplit = _split()
	var binder3: ModsSplit = _bind(split, names)
	split.split_offset += 120
	split.notification(Container.NOTIFICATION_SORT_CHILDREN)
	var dragged_left: float = _left(split)
	split.drag_ended.emit()
	check(_stored(names) > 0.0, "a share is stored")
	check(absf(_stored(names) - dragged_left / (WIDTH - 12.0)) < 0.001, "the dragged position is what is stored")
	_free(split)
	var reopened: LayerNames = LayerNames.new(names._path)
	var again: VisibleSplit = _split()
	var binder4: ModsSplit = _bind(again, reopened)
	check(absf(_left(again) - dragged_left) <= 1.0, "restart: %s vs %s" % [_left(again), dragged_left])
	_free(again)
	_drop(names)


func test_dragging_past_a_minimum_stores_the_clamped_position() -> void:
	var names: LayerNames = _settings()
	var split: VisibleSplit = _split()
	var binder5: ModsSplit = _bind(split, names)
	split.split_offset = 5000
	split.notification(Container.NOTIFICATION_SORT_CHILDREN)
	split.drag_ended.emit()
	check(_right(split) >= ModsSplit.MIN_RIGHT - 0.5, "right still usable: %s" % _right(split))
	var stored: float = _stored(names)
	check(stored < 1.0 and stored > 0.0, "a valid share is stored: %s" % stored)
	_free(split)
	_drop(names)


func test_a_resize_during_a_drag_or_of_the_height_only_leaves_the_divider_alone() -> void:
	var names: LayerNames = _settings()
	var split: VisibleSplit = _split()
	var binder: ModsSplit = _bind(split, names)
	split.drag_started.emit()
	split.split_offset += 150
	split.notification(Container.NOTIFICATION_SORT_CHILDREN)
	var dragged_left: float = _left(split)
	split.size = Vector2(WIDTH, 640.0)
	split.resized.emit()
	split.notification(Container.NOTIFICATION_SORT_CHILDREN)
	check_equal(_left(split), dragged_left, "a resize in the middle of a drag does not undo it")
	split.drag_ended.emit()
	split.size = Vector2(WIDTH, 700.0)
	split.resized.emit()
	split.notification(Container.NOTIFICATION_SORT_CHILDREN)
	check_equal(_left(split), dragged_left, "a height-only change keeps the dragged position")
	check(absf(binder.share - dragged_left / (WIDTH - 12.0)) < 0.001, "and the share is the dragged one")
	_free(split)
	_drop(names)


func test_resize_keeps_the_share_and_the_minimums() -> void:
	var names: LayerNames = _settings()
	names.set_ui_value(ModsSplit.KEY, 0.5)
	var split: VisibleSplit = _split()
	var binder6: ModsSplit = _bind(split, names)
	for width: float in [1400.0, 800.0, 700.0, 620.0]:
		split.size = Vector2(width, 600.0)
		split.resized.emit()
		var available: float = _left(split) + _right(split)
		check_equal(available, width - 12.0, "panes fill %s" % width)
		check(_left(split) >= ModsSplit.MIN_LEFT - 0.5, "left usable at %s: %s" % [width, _left(split)])
		check(_right(split) >= ModsSplit.MIN_RIGHT - 0.5, "right usable at %s: %s" % [width, _right(split)])
	split.size = Vector2(1400.0, 600.0)
	split.resized.emit()
	check(absf(_left(split) - 0.5 * (1400.0 - 12.0)) <= 1.0, "back to the saved share when there is room")
	_free(split)
	_drop(names)


func test_mods_tab_uses_the_split_and_keeps_its_node_paths() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var split: Node = screen.get_node("%ProfilesAndPlay")
	check(split is HSplitContainer, "the mods tab body is a split container")
	check(split is VisibleSplit, "with a visible divider")
	check_equal(screen.get_node("%LoadOrder").get_parent(), split, "load order is the left pane")
	check_equal(screen.get_node("%Details").get_parent(), split, "Details is the right pane")
	check(screen.get_node("%OrderActions") is HBoxContainer, "the toolbar is one row and never wraps")
	check((split as VisibleSplit).memory != null, "the divider memory is bound")
	check_equal((split as VisibleSplit).memory.share, ModsSplit.DEFAULT_SHARE, "no saved value on a fresh settings file")
	screen.free()
	_finish(model)


func test_real_panes_stay_narrow_enough_for_small_windows() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var left: float = (screen.get_node("%LoadOrder") as Control).get_combined_minimum_size().x
	var right: float = (screen.get_node("%Details") as Control).get_combined_minimum_size().x
	# The one-row toolbar (it never wraps) sets the list pane's minimum.
	check(left <= 420.0, "the list pane does not force itself wider than its toolbar: %s" % left)
	check(right <= ModsSplit.MIN_RIGHT, "the Details pane keeps its own minimum: %s" % right)
	screen.free()
	_finish(model)

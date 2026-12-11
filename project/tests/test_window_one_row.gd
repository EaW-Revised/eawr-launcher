extends ManagerTestCase
## game#10209: at every window width the manager allows, the top bar (with its widest Play label), the order buttons
## with Save and Revert, and all Details tabs each stay on one row, wherever the player has put the divider. Lays out
## the real main scene headless.

var _host: Node = null


func _frames() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	for index: int in 3:
		await tree.process_frame


## The real main scene's manager at `width`, with the divider saved at `share` (null: never dragged).
func _lay_out(model: ManagerModel, width: int, share: Variant) -> ManagerScreen:
	_host = Node.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(_host)
	var root: Control = (load("res://main.tscn") as PackedScene).instantiate() as Control
	root.set_script(null)
	_host.add_child(root)
	if share != null:
		model.names.set_ui_value(ModsSplit.KEY, share)
	var manager: ManagerScreen = root.get_node("%Manager") as ManagerScreen
	manager.bind(model)
	(manager.get_node("%AdvancedMode") as CheckBox).button_pressed = true # the widest case: every tab
	manager.render()
	(manager.get_node("%Play") as Button).text = "Play another instance"
	root.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	root.size = Vector2(width, 700)
	await _frames()
	check_equal(int(root.size.x), width, "nothing forces the window wider")
	return manager


## A wrapped child starts again at the left of its row.
func _check_one_row(row: Control, label: String) -> void:
	var end: float = 0.0
	for child: Node in row.get_children():
		var control: Control = child as Control
		if control == null or not control.visible:
			continue
		check(control.position.x >= end - 0.5, "%s: %s wraps to a second row (row width %d)" % [label, control.name, row.size.x])
		end = control.position.x + control.size.x
	check(end <= row.size.x + 0.5, "%s: ends at %d of %d" % [label, end, row.size.x])


func _check_whole(manager: ManagerScreen, label: String) -> void:
	_check_one_row(manager.get_node("TopBar") as Control, label + " top bar")
	_check_one_row(manager.get_node("%OrderActions") as Control, label + " order buttons")
	var details: TabContainer = manager.get_node("%Details") as TabContainer
	var bar: TabBar = details.get_tab_bar()
	var needed: float = 0.0
	for index: int in bar.tab_count:
		needed += bar.get_tab_rect(index).size.x
	check_equal(bar.tab_count, 6, label + " Details to Records")
	check(needed <= bar.size.x + 0.5, "%s: the tabs need %d, the bar has %d" % [label, needed, bar.size.x])


func test_every_row_stays_whole_at_the_minimum_and_the_default_width() -> void:
	for width: int in [MainWindowGeometry.MIN_SIZE.x, MainWindowGeometry.DEFAULT_SIZE.x]:
		for share: Variant in [null, 0.2, 0.9]:
			var model: ManagerModel = _open([], true)
			var manager: ManagerScreen = await _lay_out(model, width, share)
			_check_whole(manager, "width %d, divider %s:" % [width, share])
			_host.free()
			_finish(model)


func test_a_drag_cannot_wrap_the_buttons_or_cut_the_tabs() -> void:
	for offset: int in [-4000, 4000]:
		var model: ManagerModel = _open([], true)
		var manager: ManagerScreen = await _lay_out(model, MainWindowGeometry.MIN_SIZE.x, null)
		var split: VisibleSplit = manager.get_node("%ProfilesAndPlay") as VisibleSplit
		split.drag_started.emit()
		split.split_offset += offset
		split.notification(Container.NOTIFICATION_SORT_CHILDREN)
		split.drag_ended.emit()
		await _frames()
		_check_whole(manager, "after a drag of %d:" % offset)
		_host.free()
		_finish(model)

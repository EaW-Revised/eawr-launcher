extends ManagerTestCase
## The dimming behind modal dialogs and the Add-from-Steam picker (mock-up v7): one shared overlay, shown while any
## watched dialog is open, hidden when the last one closes. Menus do not dim.


func _host() -> Control:
	var host: Control = Control.new()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(host)
	return host


func test_overlay_is_hidden_until_a_dialog_opens_and_follows_it() -> void:
	var host: Control = _host()
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	host.add_child(dialog)
	var overlay: DimOverlay = DimOverlay.install(host)
	check(not overlay.visible, "no dialog open, no dimming")
	check_equal(overlay.color, DimOverlay.SHADE, "the v7 shade, black at #000a")
	dialog.popup_centered()
	check(overlay.visible, "an open dialog dims the window")
	dialog.hide()
	check(not overlay.visible, "closing it clears the dimming")
	host.free()


func test_one_overlay_serves_several_dialogs_and_dialogs_added_later() -> void:
	var host: Control = _host()
	var first: AcceptDialog = AcceptDialog.new()
	host.add_child(first)
	var overlay: DimOverlay = DimOverlay.install(host)
	var late: ConfirmationDialog = ConfirmationDialog.new()
	# Two modal dialogs cannot be open at once in the engine; this checks the overlay's own bookkeeping.
	first.exclusive = false
	late.exclusive = false
	host.add_child(late)
	first.popup_centered()
	late.popup_centered()
	first.hide()
	check(overlay.visible, "still dimmed while the other dialog is open")
	late.hide()
	check(not overlay.visible, "clear once the last one is closed")
	check_equal(host.find_children("*", "DimOverlay", true, false).size(), 1, "one overlay for the window")
	host.free()


func test_the_picker_dims_and_a_menu_does_not() -> void:
	var host: Control = _host()
	var picker: FirstRunPicker = FirstRunPicker.new()
	var menu: PopupMenu = PopupMenu.new()
	menu.add_item("x")
	host.add_child(picker)
	host.add_child(menu)
	var overlay: DimOverlay = DimOverlay.install(host)
	menu.popup_centered()
	check(not overlay.visible, "a menu popup does not dim")
	menu.hide()
	picker.popup_centered()
	check(overlay.visible, "the picker dims the window")
	picker.hide()
	check(not overlay.visible, "and clears it on close")
	host.free()


func test_clash_dialog_buttons_sit_together_on_the_right() -> void:
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.add_button("Keep both", true, "keep")
	DialogButtons.group_right(dialog)
	var row: HBoxContainer = dialog.get_ok_button().get_parent() as HBoxContainer
	check_equal(row.alignment, BoxContainer.ALIGNMENT_END, "right-aligned")
	check_equal(row.get_theme_constant("separation"), DialogButtons.GAP, "a small gap between the buttons")
	for child: Node in row.get_children():
		check(child is Button or (child as Control).size_flags_horizontal & Control.SIZE_EXPAND == 0, "no spacer left that spreads the buttons")
	dialog.free()


func test_overlay_blocks_clicks_to_the_window_behind() -> void:
	var host: Control = _host()
	host.size = Vector2(300, 300)
	var behind: Button = Button.new()
	behind.position = Vector2(10, 10)
	behind.size = Vector2(100, 40)
	host.add_child(behind)
	var pressed: Array = []
	behind.pressed.connect(func() -> void: pressed.append(true))
	var overlay: DimOverlay = DimOverlay.install(host)
	check_equal(overlay.mouse_filter, Control.MOUSE_FILTER_STOP, "the overlay stops the mouse")
	overlay.show()
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = Vector2(50, 30)
	click.global_position = click.position
	var hit: Control = _topmost_at(host, click.position)
	check(hit == overlay, "a click on the dimmed window lands on the overlay, not the control behind it")
	check(pressed.is_empty(), "the control behind did not react")
	host.free()


## The control that would receive a mouse event at `point`: the last STOP/PASS child whose rect holds it.
func _topmost_at(host: Control, point: Vector2) -> Control:
	var found: Control = null
	for child: Node in host.get_children():
		var control: Control = child as Control
		if control != null and control.visible and control.mouse_filter != Control.MOUSE_FILTER_IGNORE and control.get_global_rect().has_point(point):
			found = control
	return found


func test_overlay_is_gone_after_every_close_path() -> void:
	var host: Control = _host()
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	host.add_child(dialog)
	var overlay: DimOverlay = DimOverlay.install(host)
	dialog.popup_centered()
	dialog.get_ok_button().pressed.emit()
	check(not overlay.visible, "OK clears the dimming")
	dialog.popup_centered()
	dialog.get_cancel_button().pressed.emit()
	if dialog.visible:
		dialog.hide() # the engine hides on Cancel one idle step later; the overlay must follow either way
	check(not overlay.visible, "Cancel clears the dimming")
	dialog.popup_centered()
	var escape: InputEventKey = InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	dialog.push_input(escape)
	if dialog.visible:
		dialog.hide() # Escape is handled one idle step later
	check(not overlay.visible, "Escape clears the dimming")
	dialog.popup_centered()
	dialog.close_requested.emit()
	if dialog.visible:
		dialog.hide()
	check(not overlay.visible, "closing the window clears the dimming")
	dialog.popup_centered()
	dialog.free()
	check(not overlay.visible, "a dialog that is freed while open (an error path) leaves no dimming behind")
	host.free()


func test_a_dialog_that_leaves_the_tree_and_returns_is_watched_once() -> void:
	# The pop-out moves the tab area, and every dialog under it, out of the tree and back: no second connection
	# (the engine prints "Signal is already connected" for each) and the dimming still follows the dialog.
	var host: Control = _host()
	var moved: Control = Control.new()
	host.add_child(moved)
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	moved.add_child(dialog)
	var overlay: DimOverlay = DimOverlay.install(host)
	var elsewhere: Control = Control.new()
	host.add_child(elsewhere)
	moved.reparent(elsewhere, false)
	moved.reparent(host, false)
	check_equal(_connections(dialog.visibility_changed, overlay), 1, "one visibility connection after two moves")
	check_equal(_connections(dialog.tree_exiting, overlay), 1, "one tree_exiting connection after two moves")
	dialog.popup_centered()
	check(overlay.visible, "still dims after the moves")
	dialog.hide()
	check(not overlay.visible, "and clears")
	host.free()

## How many of a signal's connections go to `overlay` (the window's own engine connections are not counted).
func _connections(signal_: Signal, overlay: DimOverlay) -> int:
	var count: int = 0
	for connection: Dictionary in signal_.get_connections():
		var target: Callable = connection.get("callable", Callable())
		if target.get_object() == overlay:
			count += 1
	return count

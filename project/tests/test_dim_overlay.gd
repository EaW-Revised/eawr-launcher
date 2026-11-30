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

extends ManagerTestCase
## The "Rendering engine" dropdown on a profile's Launch tab.


func test_render_driver_dropdown_follows_selected_profile() -> void:
	var model: ManagerModel = _open([], true)
	model.selected["launch"] = {"frame_rate_limit": 60, "render_driver": "d3d12"}
	var screen: ManagerScreen = _screen(model)
	var box: OptionButton = screen.get_node("%RenderDriver") as OptionButton
	var row: Control = screen.get_node("%RenderRow") as Control
	check(box.item_count == 2 and box.get_item_text(0) == "Default (Vulkan)" and box.get_item_text(1) == "Direct3D 12", "the two engines")
	check(row.visible == (OS.get_name() == "Windows"), "the row is for Windows only")
	check(box.selected == 1, "saved Direct3D 12 is selected for this profile")
	model.selected = {"id": "second", "name": "Second", "layers": [], "launch": {"frame_rate_limit": 60}}
	model.changed.emit()
	check(box.selected == 0, "another profile defaults to Vulkan")
	screen.free()
	_finish(model)


func test_render_row_saves_only_direct3d_12() -> void:
	var driver: OptionButton = OptionButton.new()
	driver.add_item("Default (Vulkan)")
	driver.add_item("Direct3D 12")
	var box: Control = Control.new()
	var last: Label = Label.new()
	var row: RenderRow = RenderRow.new(box, driver, last)
	check_equal(row.value(), "", "default writes nothing")
	row.select({"render_driver": "d3d12"})
	check_equal(row.value(), "d3d12", "d3d12 selected")
	row.select({"render_driver": "vulkan"})
	check_equal(row.value(), "", "an unknown saved value is the default")
	driver.free()
	box.free()
	last.free()

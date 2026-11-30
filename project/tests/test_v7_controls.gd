extends OrderTestCase
## v7 fix wave, section B: controls and type as in mock-up v7. Boxed buttons in four states from the shared theme,
## a 36 px top row in the 52 px PLAY row, 14 px list and details text, and "Mods folder" in sentence case.

const ORDER_TOOLS: Array[String] = ["MoveUp", "MoveDown", "RemoveLayer", "RenameLayer", "ResetLayerName", "OpenWorkshop", "AddMenu"]
const LOAD_CHECK: Array[String] = ["RunLoadCheck", "CancelLoadCheck", "LoadCheckDetails", "SkipLoadCheck"]
const TOP_ROW: Array[String] = ["ProfilePicker", "ProfileMenu", "WorkshopMenu", "AddZip", "Refresh"]
const STATES: Array[String] = ["normal", "hover", "pressed", "disabled"]


func _boxed(button: Button, label: String) -> void:
	check(not button.flat, label + " is not flat")
	var fills: Array[Color] = []
	for state: String in STATES:
		var box: StyleBoxFlat = button.get_theme_stylebox(state) as StyleBoxFlat
		check(box != null, "%s %s is a drawn box" % [label, state])
		if box == null:
			return
		check(box.border_width_top >= 1, "%s %s has an edge" % [label, state])
		check(box.bg_color.a > 0.0, "%s %s has a fill" % [label, state])
		check(not button.has_theme_stylebox_override(state), "%s %s comes from the shared theme" % [label, state])
		fills.append(box.bg_color)
	check(fills[0] != fills[1] and fills[0] != fills[2] and fills[1] != fills[2], label + ": normal, hover and pressed differ")
	check(fills[3].a < fills[0].a, label + ": disabled is faded")


func test_order_tools_and_load_check_buttons_are_small_boxed_buttons() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var load_check: Node = screen.get_node("%LoadCheck")
	for name: String in ORDER_TOOLS + LOAD_CHECK + ["SaveOrder", "RevertOrder", "SaveLaunch", "RefreshSteamNames"]:
		var button: Button = (load_check if LOAD_CHECK.has(name) else screen).get_node("%" + name) as Button
		_boxed(button, name)
		check_equal(button.get_theme_font_size("font_size"), 14, name + " text size")
		var height: float = button.get_combined_minimum_size().y
		check(height >= 28.0 and height <= 32.0, "%s is about 30 px tall (%s)" % [name, height])
	_finish(model)


func test_launch_tab_buttons_are_not_full_width_bars() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	for name: String in ["SaveLaunch", "RefreshSteamNames"]:
		var button: Button = screen.get_node("%" + name) as Button
		check_equal(button.size_flags_horizontal & Control.SIZE_FILL, 0, name + " does not fill the row")
	_finish(model)


func test_top_row_is_36_px_in_the_52_px_play_row() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	for name: String in TOP_ROW:
		var control: Button = screen.get_node("TopBar/" + name) as Button
		_boxed(control, name)
		check_equal(control.get_combined_minimum_size().y, 36.0, name + " height")
		check_equal(control.size_flags_vertical, Control.SIZE_SHRINK_CENTER, name + " is centred in the row, not stretched")
		check_equal(control.get_theme_font_size("font_size"), 16, name + " keeps the 16 px top-row text")
	var play: Button = screen.get_node("%Play") as Button
	check_equal(play.get_combined_minimum_size().y, 52.0, "PLAY keeps its size")
	var bar: Control = screen.get_node("TopBar") as Control
	check_equal(bar.get_theme_constant("h_separation"), 8, "normal gap between the top-row controls")
	# 1200 px window minus the 16 px margins: PLAY must stay on the picker's row (a flow container wraps otherwise).
	var row: float = 0.0
	for node: Node in bar.get_children():
		var child: Control = node as Control
		if child != null and child.visible:
			row += child.get_combined_minimum_size().x + (8.0 if row > 0.0 else 0.0)
	check(row <= 1168.0, "the top row fits 1200 px with PLAY on it (%s px)" % row)
	_finish(model)


func test_list_and_details_text_is_14_px_and_check_boxes_stay_unboxed() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	for name: String in ["Layers", "LayerDetails", "Details", "OrderNote"]:
		check_equal((screen.get_node("%" + name) as Control).get_theme_font_size("font_size"), 14, name + " text size")
	var status: Label = screen.get_node("%LoadCheck").get_node("%LoadCheckStatus") as Label
	check_equal(status.get_theme_font_size("font_size"), 14, "load check status text size")
	var fog: CheckBox = screen.get_node("%NoFog") as CheckBox
	check(not (fog.get_theme_stylebox("normal") is StyleBoxFlat), "a check box is not drawn as a button box")
	_finish(model)


func test_mods_folder_source_is_sentence_case() -> void:
	check_equal(OrderListRows._source("mods:Demo", {"kind": "mods-folder"}), "Mods folder", "mods folder")
	check_equal(OrderListRows._source("manual:x", {"kind": "manual"}), "Manual", "manual")
	check_equal(OrderListRows._source("x", {}), "Local", "no kind")
	check_equal(OrderListRows._source("workshop:1", {"kind": "workshop"}), "Workshop", "workshop")


func test_launch_settings_no_longer_carry_mode_or_render_thread() -> void:
	check_equal(LaunchFlags.build(72, false), {"frame_rate_limit": 72}, "only the frame rate")
	check_equal(LaunchFlags.build(null, true), {"frame_rate_limit": null, "no_fog": true}, "fog flag kept")
	var old: Dictionary = {"id": "p", "launch": {"mode": "front-end", "render_thread": "safe", "frame_rate_limit": 30}}
	var saved: Dictionary = LaunchFlags.without_retired(old)
	check_equal(saved["launch"], {"frame_rate_limit": 30}, "old values are dropped on save")
	check_equal(old["launch"]["render_thread"], "safe", "the loaded profile itself is not changed")
	var clean: Dictionary = {"id": "q", "launch": {"frame_rate_limit": null}}
	check_equal(LaunchFlags.without_retired(clean), clean, "nothing to drop")

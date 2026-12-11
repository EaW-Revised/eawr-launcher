extends OrderTestCase
## v7 fix D (owner 11-30 on LZ1 0.1.38): the Add layer / Separator popup has its own opaque panel and never lies
## over the Details / Load check side at 1200x800; the Add-layer picker shows each mod's icon (or tile) from the
## icon store's memory; the base-game rows and Revised carry icons.

const FITS: String = "res://tests/test_window_fits_warnings.gd"
const WINDOW: Rect2 = Rect2(0, 0, 1200, 800)


func test_add_popup_sits_on_its_own_panel_beside_the_load_check_text() -> void:
	var model: ManagerModel = _open([], true)
	var fits: TestCase = (load(FITS) as GDScript).new()
	var main: Control = fits.call("_main_window", model)
	var screen: ManagerScreen = main.get_node("%Manager") as ManagerScreen
	(screen.get_node("%Details") as TabContainer).current_tab = 1
	screen.render()
	fits.call("_layout", main)
	var popup: PopupPanel = screen.get_node("%AddPopup") as PopupPanel
	var anchor: Button = screen.get_node("%AddMenu") as Button
	var pane: Control = screen.get_node("%LoadOrder") as Control
	var details: Control = screen.get_node("%Details") as Control
	var height: int = AddPopupPlace.content_height(popup)
	check(height > 60, "two rows of controls give the popup its real height: %d" % height)
	var rect: Rect2i = AddPopupPlace.rect_for(anchor.get_global_rect(), pane.get_global_rect(), height, Vector2i(WINDOW.size))
	check(Rect2(rect).intersection(details.get_global_rect()).get_area() == 0.0,
		"popup %s does not cover the Details / Load check side %s" % [rect, details.get_global_rect()])
	check(WINDOW.encloses(Rect2(rect)), "popup inside the 1200x800 window: %s" % rect)
	check(rect.position.y >= int(anchor.get_global_rect().end.y), "opens under the Add… button")
	check(rect.size.x >= AddPopupPlace.MIN_WIDTH, "wide enough for the separator row")
	var low: Rect2i = AddPopupPlace.rect_for(Rect2(0, 760, 40, 30), Rect2(0, 100, 500, 700), height, Vector2i(1200, 800))
	check(low.end.y <= 800 and low.position.y < 760, "near the bottom it opens above the button: %s" % low)
	AddPopupPlace.open(popup, anchor, pane)
	var shown: Rect2 = Rect2(Vector2(popup.position), Vector2(popup.size))
	check(shown.intersection(details.get_global_rect()).get_area() == 0.0, "the opened popup %s stays off the Details side" % shown)
	check(WINDOW.encloses(shown), "the opened popup fits the window: %s" % shown)
	var style: StyleBoxFlat = popup.get_theme_stylebox("panel") as StyleBoxFlat
	check(style != null and style.bg_color.a == 1.0, "the popup draws an opaque panel behind its rows")
	var themed: StyleBoxFlat = (load("res://theme/launcher_theme.tres") as Theme).get_stylebox("panel", "PopupPanel") as StyleBoxFlat
	check(themed != null and themed.bg_color.a == 1.0, "every PopupPanel gets an opaque panel from the shared theme")
	var form: Control = popup.get_child(0) as Control
	check(form.get_combined_minimum_size().x <= float(popup.size.x), "the rows fit the popup width: %s > %s" % [form.get_combined_minimum_size().x, popup.size.x])
	popup.hide()
	main.free()
	_finish(model)


func test_add_picker_shows_icons_from_memory_only() -> void:
	var model: ManagerModel = _open([], true)
	model.records.append({"key": "mods:Third", "name": "Third Party", "kind": "manual"})
	# Real window 11-30: a long Workshop name made the picker, and so the popup, 686 px wide.
	model.records.append({"key": "mods:Long", "name": "Stargate - Empire at War: Pegasus Chronicles [Open Beta] ".repeat(3), "kind": "manual"})
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var choice: OptionButton = screen.get_node("%AddLayerChoice") as OptionButton
	check(choice.item_count > 0, "the picker lists mods")
	for index: int in choice.item_count:
		check(choice.get_item_icon(index) != null, "entry %d has an icon or tile" % index)
	var key: String = str(editor._available[choice.item_count - 1].get("key"))
	var image: Image = Image.create(24, 24, false, Image.FORMAT_RGBA8)
	image.fill(Color.BLUE)
	editor.extras.icons.apply({"key": key, "small": image, "large": null, "source": "Icon.ico"})
	var icon: Texture2D = choice.get_item_icon(choice.item_count - 1)
	check(icon != null and icon.get_image().get_pixel(12, 12).b > 0.9, "a loaded picture replaces the tile in the picker")
	var reads: int = editor.extras.icons.disk_reads
	model.changed.emit()
	screen.render()
	check_equal(editor.extras.icons.disk_reads, reads, "opening the picker and re-rendering read nothing from disk")
	check(choice.get_popup().get_theme_constant("icon_max_width") <= ModIconStore.SMALL, "icons at most 24 px in the list")
	check(not choice.fit_to_longest_item and choice.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS, "the picker does not grow to its longest name")
	check(not choice.tooltip_text.is_empty(), "a shortened name has a tooltip")
	check(choice.get_combined_minimum_size().x < float(AddPopupPlace.MIN_WIDTH) / 2.0, "so the popup keeps the pane's width: %s" % choice.get_combined_minimum_size().x)
	screen.free()
	_finish(model)


func test_base_rows_carry_icons_and_take_the_exe_icon_once_read() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var tree: Tree = screen.get_node("%Layers") as Tree
	_show_advanced(editor)
	var rows: Dictionary = {}
	var row: TreeItem = tree.get_root().get_first_child()
	while row != null:
		rows[row.get_text(LoadOrderTree.COL_NAME)] = row
		row = row.get_next()
	for name: String in ["Forces of Corruption", "Empire at War"]:
		var base: TreeItem = rows.get(name)
		check(base != null and base.get_icon(LoadOrderTree.COL_ICON) != null, name + " row has an icon")
	var image: Image = Image.create(24, 24, false, Image.FORMAT_RGBA8)
	image.fill(Color.GREEN)
	editor.extras.icons.apply({"key": OrderListRows.FOC, "small": image, "large": null, "source": "swfoc.exe"})
	var foc: TreeItem = rows.get("Forces of Corruption")
	check(foc != null and foc.get_icon(LoadOrderTree.COL_ICON).get_image().get_pixel(12, 12).g > 0.9, "the exe icon replaces the tile")
	check_equal(foc.get_metadata(LoadOrderTree.COL_ICON), OrderListRows.FOC, "keyed for later refreshes")
	screen.free()
	_finish(model)


func test_workshop_items_steam_will_not_name_say_why() -> void:
	var hint: String = OrderListRows.unnamed_hint("workshop:3844242299", "Workshop item 3844242299")
	check_contains(hint, "private or unlisted", "says why")
	check_contains(hint, "Rename display name", "says how")
	check_equal(OrderListRows.unnamed_hint("workshop:3844242299", "My own name"), "", "a renamed item has no hint")
	check_equal(OrderListRows.unnamed_hint("mods:Local", "Workshop item 1"), "", "local mods never")


## #142 (owner 12-01): the selection highlight covers the name only; the icon stays on the row background.
func test_icon_has_its_own_column_that_never_takes_the_highlight() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	_show_advanced(screen.get_node("%LoadOrder") as LoadOrderEditor)
	var row: TreeItem = _layer_row(tree, 0)
	check(row.get_icon(LoadOrderTree.COL_ICON) != null, "the icon sits in the icon column")
	check(row.get_icon(LoadOrderTree.COL_NAME) == null, "the name cell carries no icon, so its highlight cannot cover one")
	check(not row.is_selectable(LoadOrderTree.COL_ICON), "the icon cell is never selected or highlighted")
	check(row.is_selectable(LoadOrderTree.COL_NAME), "the name cell is")
	row.select(LoadOrderTree.COL_NAME)
	check(tree.current_row() == row, "selecting the name selects the row")
	for column: int in [0, LoadOrderTree.COL_ICON, LoadOrderTree.COL_SOURCE]:
		check_equal(LoadOrderTree.click_column(column), LoadOrderTree.COL_NAME, "a click on column %d selects the name" % column)
	check_equal(LoadOrderTree.click_column(1), 1, "the checkbox keeps its own click")
	var other: TreeItem = _named_row(tree, "Forces of Corruption")
	tree.select_name(row, false)
	tree.select_name(other, true)
	check(row.is_selected(LoadOrderTree.COL_NAME) and other.is_selected(LoadOrderTree.COL_NAME), "ctrl adds a row")
	tree.select_name(other, false)
	check(other.is_selected(LoadOrderTree.COL_NAME) and not row.is_selected(LoadOrderTree.COL_NAME), "a plain click selects only that row")
	var press: InputEventMouseButton = InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_RIGHT
	press.pressed = true
	press.position = Vector2(5, 5)
	tree._click_selects_name(press)
	check_equal(press.position, Vector2(5, 5), "a right-click event is never moved (the context menu opens where it was clicked)")
	screen.free()
	_finish(model)


func test_add_picker_hover_bar_starts_at_the_name() -> void:
	var popup: PopupMenu = PopupMenu.new()
	OrderListRows.narrow_hover(popup)
	OrderListRows.narrow_hover(popup)
	var bar: StyleBoxFlat = popup.get_theme_stylebox("hover") as StyleBoxFlat
	popup.add_theme_constant_override("item_start_padding", 6)
	OrderListRows.narrow_hover(popup)
	bar = popup.get_theme_stylebox("hover") as StyleBoxFlat
	var gap: float = float(6 + ModIconStore.SMALL + popup.get_theme_constant("h_separation"))
	check_equal(bar.expand_margin_left, -gap, "the bar is pulled in by the padding, icon and gap, once however often it is applied")
	popup.free()

extends ManagerTestCase
## The top bar: Profile and Workshop menus, the green Play button with its four looks and the reason it is
## greyed out, and the narrower profile dropdown.

const LONGEST: String = "Remake 4.0 + FFT - Patched - ok - in use by instance 1"


func test_profile_menu_entries_follow_the_selection() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	for key: String in [TopMenus.NEW_PROFILE, TopMenus.NEW_COPY, TopMenus.RENAME, TopMenus.DELETE]:
		check(screen.menus.has(key), "profile menu has " + key)
		check(not screen.menus.is_disabled(key), "enabled with a profile selected: " + key)
	var popup: PopupMenu = (screen.get_node("%ProfileMenu") as MenuButton).get_popup()
	check_equal(popup.get_item_text(0), "New profile…", "first entry")
	model.game_profile = "fixture"
	screen.render()
	check(screen.menus.is_disabled(TopMenus.RENAME), "running profile cannot be renamed")
	check(screen.menus.is_disabled(TopMenus.DELETE), "running profile cannot be deleted")
	check(not screen.menus.is_disabled(TopMenus.NEW_COPY), "a running profile can still be copied")
	screen.free()
	_finish(model)


func test_workshop_menu_has_import_browse_and_the_zip_entry() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	for key: String in [TopMenus.IMPORT_COLLECTION, TopMenus.BROWSE_WORKSHOP, TopMenus.ADD_ZIP]:
		check(screen.menus.has(key), "workshop menu has " + key)
	check(not screen.menus.is_disabled(TopMenus.ADD_ZIP), "Add from zip is on while a game is found (zip import wired to it)")
	screen.menus.set_disabled(TopMenus.ADD_ZIP, true)
	var fired: Array[String] = []
	screen.menus.chosen.connect(func(key: String) -> void: fired.append(key))
	screen.menus.trigger(TopMenus.ADD_ZIP)
	check(fired.is_empty(), "a disabled entry never fires")
	screen.menus.set_disabled(TopMenus.ADD_ZIP, false)
	screen.menus.trigger(TopMenus.ADD_ZIP)
	check_equal(fired, [TopMenus.ADD_ZIP], "once enabled the hook fires")
	check(screen.get_node_or_null("%ImportCollection") == null, "no loose Import button")
	check(screen.get_node_or_null("%BrowseWorkshop") == null, "no loose Browse button")
	for gone: String in ["New", "Copy", "Rename", "Delete"]:
		check(screen.get_node_or_null("%" + gone) == null, "no loose " + gone + " button")
	screen.free()
	_finish(model)


func test_play_has_four_green_looks_and_a_reason_when_disabled() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var play: Button = screen.get_node("%Play") as Button
	check(play.custom_minimum_size.x >= 150.0 and play.custom_minimum_size.y >= 48.0, "Play is big")
	var looks: Array[Color] = []
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var box: StyleBoxFlat = play.get_theme_stylebox(state) as StyleBoxFlat
		check(box != null, "Play has a " + state + " look")
		looks.append(box.bg_color)
		check(box.bg_color.g > box.bg_color.r and box.bg_color.g > box.bg_color.b, "green in " + state)
	for index: int in looks.size():
		for other: int in range(index + 1, looks.size()):
			check(looks[index] != looks[other], "Play looks differ %d/%d" % [index, other])
	check_equal(play.get_theme_color("font_disabled_color"), PlayStyle.TEXT_DISABLED, "faded text when disabled")
	if play.disabled:
		check(not play.tooltip_text.is_empty(), "disabled Play says why")
	else:
		check(play.tooltip_text.is_empty(), "enabled Play has no reason")
	screen.free()
	_finish(model)


func test_disabled_play_names_its_reason() -> void:
	var model: ManagerModel = _open([], false)
	var screen: ManagerScreen = _screen(model)
	var play: Button = screen.get_node("%Play") as Button
	check(play.disabled, "no profile: Play disabled")
	check(not play.tooltip_text.is_empty(), "no profile: Play says why")
	screen.free()
	_finish(model)
	model = _open([], true)
	screen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	editor.add_layer(model.records[1])
	screen.render()
	play = screen.get_node("%Play") as Button
	check(play.disabled, "unsaved order: Play disabled")
	check_equal(play.tooltip_text, "Save or revert the load order first.", "unsaved order reason")
	screen.free()
	_finish(model)


func test_profile_dropdown_is_narrower_and_still_fits_the_longest_entry() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var picker: MiddleOptionButton = screen.get_node("%ProfilePicker") as MiddleOptionButton
	check(picker.custom_minimum_size.x <= 520.0, "dropdown at most 520 px")
	check_equal(picker.size_flags_horizontal & Control.SIZE_EXPAND, 0, "dropdown no longer stretches")
	var font: Font = ThemeDB.fallback_font
	check_equal(TextFit.middle(LONGEST, font, 16, picker.custom_minimum_size.x - 40.0), LONGEST, "longest entry shown whole")
	screen.free()
	_finish(model)


func test_launch_tab_keeps_its_other_controls() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	for name: String in ["FPS", "UseMyFPS", "NoFog", "SaveLaunch", "CheckBeforePlay"]:
		check(screen.get_node_or_null("%" + name) != null, name + " is still on the Launch tab")
	screen.free()
	_finish(model)

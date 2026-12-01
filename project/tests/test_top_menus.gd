extends ManagerTestCase
## The top bar: Profile and Workshop menus, the green Play button with its four looks and the reason it is
## greyed out, and the narrower profile dropdown.

const LONGEST: String = "Remake 4.0 + FFT - Patched - ready - in use by instance 1"


func test_popup_press_style_is_restored_on_release_and_close() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var popup: PopupMenu = (screen.get_node("%ProfileMenu") as MenuButton).get_popup()
	var mouse: InputEventMouseButton = InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	popup.window_input.emit(mouse)
	check(popup.has_theme_stylebox_override("hover"), "press applies menu item style")
	mouse.pressed = false
	popup.window_input.emit(mouse)
	check(not popup.has_theme_stylebox_override("hover"), "release restores hover style")
	mouse.pressed = true
	popup.window_input.emit(mouse)
	popup.popup_hide.emit()
	check(not popup.has_theme_stylebox_override("hover"), "closing restores hover style")
	screen.free()
	_finish(model)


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
	check_equal(play.text, "▶ PLAY", "Play glyph survives render")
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


func test_profile_menu_has_the_mod_list_import_and_export() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var popup: PopupMenu = (screen.get_node("%ProfileMenu") as MenuButton).get_popup()
	var titles: PackedStringArray = PackedStringArray()
	for index: int in popup.item_count:
		titles.append(popup.get_item_text(index))
	check(titles.has("Import mod list…") and titles.has("Export mod list…"), "profile menu lists import and export")
	check(screen.get_node_or_null("%ImportModlist") == null and screen.get_node_or_null("%ExportModlist") == null, "no loose list buttons")
	check(not screen.menus.is_disabled(TopMenus.EXPORT_LIST), "export is available with a profile")
	screen.menus.trigger(TopMenus.EXPORT_LIST)
	var found: bool = false
	for child: Node in (screen.get_node("%LoadOrder") as LoadOrderEditor).get_children():
		if child is AcceptDialog and (child as AcceptDialog).visible and (child as AcceptDialog).title.begins_with("Export"):
			found = true
			(child as AcceptDialog).hide()
	check(found, "the export entry opens the export dialog")
	model.game_profile = "fixture"
	screen.render()
	check(screen.menus.is_disabled(TopMenus.IMPORT_LIST), "a running profile cannot import a list")
	screen.free()
	_finish(model)


func test_play_reasons_for_uncertain_primary_and_incomplete_collection() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var play: Button = screen.get_node("%Play") as Button
	model.instances = InstanceState.new("user://play-reason-test")
	model.instances.rows = [{"id": 1, "profile": "fixture", "pid": 1, "started": 0.0, "verified": false}]
	screen.render()
	check(play.disabled, "unverified instance 1 disables Play")
	check_contains(play.tooltip_text, "Instance 1 is not verified", "primary_uncertain reason")
	model.instances = null
	DirAccess.make_dir_recursive_absolute(model.profile_lists.state.directory)
	var profile: Dictionary = model.selected.duplicate(true)
	profile["layers"] = [{"key": "workshop:999", "enabled": false, "collection_missing": true}]
	model.profile_lists.state.write(profile, [])
	screen.render()
	check(WorkshopCollectionProfile.incomplete(model), "fixture profile is an incomplete collection")
	check(play.disabled, "incomplete collection disables Play")
	check_contains(play.tooltip_text, "collection is incomplete", "incomplete reason")
	screen.free()
	_finish(model)


func test_delete_profile_asks_before_deleting() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var dialog: ConfirmationDialog = screen.get_node("%DeleteDialog") as ConfirmationDialog
	check(not dialog.visible, "no confirmation before the menu entry")
	screen.menus.trigger(TopMenus.DELETE)
	check(dialog.visible, "Delete opens a confirmation")
	check_contains(dialog.dialog_text, "Installed mods are kept", "confirmation says mods are kept")
	check_contains(dialog.dialog_text, str(model.selected.get("name", "")), "confirmation names the profile")
	dialog.hide()
	check(not model.busy, "cancelling deletes nothing")
	screen.free()
	_finish(model)


func test_tab_reaches_the_menus_and_play() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	for name: String in ["ProfileMenu", "WorkshopMenu", "Play"]:
		var control: Control = screen.get_node("%" + name) as Control
		check_equal(control.focus_mode, Control.FOCUS_ALL, name + " takes focus")
		check(not control.focus_next.is_empty(), name + " is in the Tab chain")
	var seen: Dictionary = {}
	var current: Control = screen.get_node("%ProfilePicker") as Control
	for step: int in 80:
		seen[current.name] = true
		current = current.get_node(current.focus_next) as Control
	check(seen.has("ProfileMenu") and seen.has("WorkshopMenu") and seen.has("Play"), "Tab walk reaches both menus and Play")
	screen.free()
	_finish(model)

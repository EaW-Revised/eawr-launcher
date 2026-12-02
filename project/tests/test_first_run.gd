extends ManagerTestCase
## The first-run card: Add from Steam picks numbered in picking order, the load-order hint and the non-blocking
## warning when a patch would load below its base, and when the card is shown at all.

const BASE: String = "workshop:1770851727"
const PATCH: String = "workshop:2794270450"
const SUBPATCH: String = "workshop:3229239424"
const OTHER: String = "workshop:3387971722"


func _chains() -> ChainParents:
	return ChainParents.new(ManagerState.object(JSON.parse_string(FileAccess.get_file_as_string("res://data/known-chains.json"))))


func _picks() -> FirstRunPicks:
	var picks: FirstRunPicks = FirstRunPicks.new()
	picks.chains = _chains()
	return picks


func test_known_chains_give_direct_and_inherited_parents() -> void:
	var chains: ChainParents = _chains()
	check_equal(chains.parents_of(PATCH), [BASE] as Array[String], "direct parent")
	check_equal(chains.ancestors_of(SUBPATCH), [PATCH, BASE] as Array[String], "every ancestor, nearest first")
	check_equal(chains.parents_of(OTHER), [] as Array[String], "unknown mod has no parents")
	check_equal(chains.parents_of("mods:Leaf", {"parents": [{"key": "mods:Parent"}]}), ["mods:Parent"] as Array[String], "service row parents")


func test_picks_are_numbered_in_picking_order_top_is_highest() -> void:
	var picks: FirstRunPicks = _picks()
	picks.toggle(BASE)
	picks.toggle(PATCH)
	check_equal(picks.number(BASE), 1, "first pick is #1")
	check_equal(picks.number(PATCH), 2, "second pick is #2")
	check_equal(picks.keys_top_first(), [PATCH, BASE] as Array[String], "top row is the highest number")
	check(picks.warnings().is_empty(), "base first, patch after: no warning")
	picks.toggle(BASE)
	check_equal(picks.number(PATCH), 1, "numbers close up after a removal")
	check_equal(picks.number(BASE), 0, "an unpicked mod has no number")


func test_up_down_and_the_ends() -> void:
	var picks: FirstRunPicks = _picks()
	picks.set_keys([BASE, OTHER] as Array[String])
	check(not picks.can_move_up(OTHER) and picks.can_move_down(OTHER), "top row cannot go up")
	check(picks.can_move_up(BASE) and not picks.can_move_down(BASE), "bottom row cannot go down")
	picks.move_up(BASE)
	check_equal(picks.keys_low_to_high(), [OTHER, BASE] as Array[String], "up raises the number")
	picks.move_down(BASE)
	check_equal(picks.keys_low_to_high(), [BASE, OTHER] as Array[String], "down lowers it again")
	picks.move_down(BASE)
	check_equal(picks.keys_low_to_high(), [BASE, OTHER] as Array[String], "down at the bottom does nothing")


func test_patch_below_its_base_warns_and_fix_order_moves_it_above() -> void:
	var picks: FirstRunPicks = _picks()
	picks.toggle(PATCH)
	picks.toggle(BASE)
	var found: Array[Dictionary] = picks.warnings()
	check_equal(found.size(), 1, "one warning")
	check_equal(found[0], {"patch": PATCH, "base": BASE}, "names the pair")
	check(picks.fix(), "fix reports a change")
	check_equal(picks.keys_top_first(), [PATCH, BASE] as Array[String], "patch is above its base")
	check(picks.warnings().is_empty(), "no warning after the fix")
	check(not picks.fix(), "nothing left to fix")


func test_inherited_base_and_unrelated_picks() -> void:
	var picks: FirstRunPicks = _picks()
	picks.set_keys([SUBPATCH, OTHER, BASE] as Array[String])
	check_equal(picks.warnings().size(), 1, "the sub-patch is below its base (the unpicked middle patch is ignored)")
	picks.fix()
	check(picks.warnings().is_empty(), "fixed")
	check(picks.number(SUBPATCH) > picks.number(BASE), "child above base")
	var unknown: FirstRunPicks = _picks()
	unknown.set_keys([OTHER, "mods:Leaf", "mods:Parent"] as Array[String])
	check(unknown.warnings().is_empty(), "no parent known = no warning")


func test_picker_shows_hint_warning_and_never_blocks_add() -> void:
	var model: ManagerModel = _open([])
	model.records[0]["parents"] = [{"key": "mods:Parent"}]
	var screen: ManagerScreen = _screen(model)
	var picker: FirstRunPicker = screen.first_run_card.picker
	picker.open(model, ["mods:Leaf", "mods:Parent"] as Array[String], ChainParents.new())
	check_contains((picker.find_child("Hint", true, false) as Label).text, "base mods first (#1)", "one-line hint")
	var panel: StyleBoxFlat = picker.get_theme_stylebox("panel") as StyleBoxFlat
	check(panel != null and is_equal_approx(panel.bg_color.a, 1.0), "the picker panel is opaque, nothing shows through")
	var warning: PanelContainer = picker.find_child("Warning", true, false) as PanelContainer
	check(warning.visible, "patch below base shows the yellow line")
	check_contains((picker.find_child("WarningText", true, false) as Label).text, "would load before its base", "wording")
	var add: Button = picker.find_child("PickerAdd", true, false) as Button
	check(not add.disabled, "Add stays enabled")
	check_equal(add.text, "Add 2 mods", "count on the button")
	var accepted: Array = []
	picker.accepted.connect(func(keys: Array[String]) -> void: accepted.append(keys))
	(picker.find_child("FixOrder", true, false) as Button).pressed.emit()
	check(not warning.visible, "fix order clears it")
	add.pressed.emit()
	check_equal(accepted, [["mods:Parent", "mods:Leaf"]], "the card gets the fixed order, #1 first")
	picker.hide()
	screen.free()
	_finish(model)


func test_picker_follows_the_v7_look() -> void:
	var model: ManagerModel = _open([])
	model.records[0]["parents"] = [{"key": "mods:Parent"}]
	var screen: ManagerScreen = _screen(model)
	var picker: FirstRunPicker = screen.first_run_card.picker
	picker.open(model, ["mods:Leaf", "mods:Parent"] as Array[String], ChainParents.new())
	for number: int in [1, 2]:
		var row: PanelContainer = picker.find_child("Pick%d" % number, true, false) as PanelContainer
		check(row != null, "pick row %d exists" % number)
		var picture: TextureRect = row.find_child("Picture", true, false) as TextureRect
		check(picture != null and picture.texture != null, "pick row %d has a picture or an initials tile" % number)
		check_equal(picture.custom_minimum_size, Vector2(FirstRunPicker.ICON_SIDE, FirstRunPicker.ICON_SIDE), "picture size")
	var patch_row: PanelContainer = picker.find_child("Pick1", true, false) as PanelContainer
	var base_row: PanelContainer = picker.find_child("Pick2", true, false) as PanelContainer
	check_equal((patch_row.get_theme_stylebox("panel") as StyleBoxFlat).bg_color, FirstRunPicker.WARNING_FILL, "the patch row below its base is amber")
	check_equal((base_row.get_theme_stylebox("panel") as StyleBoxFlat).bg_color, FirstRunPicker.PICK_FILL, "a normal picked row is blue-grey")
	check_equal((picker.find_child("WarningTriangle", true, false) as Label).text, "⚠", "the warning line has the triangle")
	check_contains((picker.find_child("AvailableHeading", true, false) as Label).text, "STEAM WORKSHOP (", "heading counts the workshop mods")
	check_contains((picker.find_child("AvailableHeading", true, false) as Label).text, " more) AND", "v7 words the workshop count '(n more)'")
	check_contains((picker.find_child("AvailableHeading", true, false) as Label).text, "GAME MODS FOLDER (", "heading counts the Mods folder")
	var add: Button = picker.find_child("PickerAdd", true, false) as Button
	check_equal((add.get_theme_stylebox("normal") as StyleBoxFlat).bg_color, PrimaryStyle.FILL, "Add N mods is the blue primary button")
	check(add.get_theme_stylebox("disabled") != add.get_theme_stylebox("normal"), "its disabled look differs")
	(picker.find_child("FixOrder", true, false) as Button).pressed.emit()
	var fixed: PanelContainer = picker.find_child("Pick1", true, false) as PanelContainer
	check_equal((fixed.get_theme_stylebox("panel") as StyleBoxFlat).bg_color, FirstRunPicker.PICK_FILL, "no amber row once the order is fixed")
	picker.hide()
	screen.free()
	_finish(model)


func test_picker_rows_have_buttons_and_cancel_keeps_the_cards_picks() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	var card: FirstRunCard = screen.first_run_card
	card.picks.set_keys(["mods:Leaf"] as Array[String])
	card.picker.open(model, card.picks.keys_low_to_high(), ChainParents.new())
	var up: Button = card.picker.find_child("Up", true, false) as Button
	check(up.disabled, "a single pick cannot move up")
	card.picker.picks.toggle("mods:Parent")
	check_equal(card.picker.picks.size(), 2, "working copy changed")
	(card.picker.find_child("PickerCancel", true, false) as Button).pressed.emit()
	check_equal(card.picks.keys_low_to_high(), ["mods:Leaf"] as Array[String], "cancel discards the changes")
	screen.free()
	_finish(model)


func test_card_buttons_follow_picks_and_name() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	var go: Button = screen.get_node("%CreateFromPicks") as Button
	check(go.disabled, "no picks, no profile from picks")
	check(go.disabled, "step 2 is disabled without a profile")
	screen.first_run_card.picks.set_keys(["mods:Leaf"] as Array[String])
	screen.first_run_card.update()
	check(go.disabled, "step 2 stays unavailable without a profile")
	check_contains((screen.get_node("%PicksSummary") as Label).text, "1 mod picked", "summary")
	(screen.get_node("%PicksName") as LineEdit).text = " "
	screen.first_run_card.update()
	check(go.disabled, "empty name disables it")
	screen.free()
	_finish(model)


func test_card_returns_after_skip_when_every_profile_is_deleted() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "profile.delete", {"id": "fixture"}, 8)
	_add(plan, "profile.list", {}, 9)
	var model: ManagerModel = _open(plan, true)
	check(not model.first_run, "never shown while a profile exists")
	model.skip()
	model.delete_profile()
	_pump(model)
	check(model.first_run, "back once no profile is left, even after Skip")
	_finish(model)


func test_card_is_the_numbered_welcome_card_and_the_active_step_follows_the_picks() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	var card: FirstRunCard = screen.first_run_card
	check_equal((screen.find_child("WelcomeTitle", true, false) as Label).text, "Welcome to Empire at War: Revised", "the card has the mock-up's title")
	for step: String in ["Step1", "Step2", "Step3"]:
		check(screen.find_child(step, true, false) != null, step + " is a block of the card")
	check_equal(card.layout.active, 0, "step 1 is active before anything is picked")
	check_equal((screen.get_node("%ProfilePicker") as OptionButton).get_item_text(0), "Unmodded FoC - ready", "empty store: the picker still lists Unmodded FoC")
	for node_name: String in ["ProfileMenu", "WorkshopMenu", "AddZip", "Refresh"]:
		check((screen.get_node("%" + node_name) as BaseButton).disabled, node_name + " is disabled on the welcome card")
	check(screen.get_node_or_null("%Skip") == null, "no skip link: Unmodded FoC is reached through the Profile picker (v7 draws no link)")
	check(is_equal_approx((screen.find_child("Step3", true, false) as Control).modulate.a, 0.45), "unreachable Play step is greyed")
	var zip: Button = screen.get_node("%AddFromZip") as Button
	var importer: ZipImportController = screen.get_node("ZipImport") as ZipImportController
	check(zip.pressed.is_connected(importer.request), "zip button uses the Workshop importer")
	check(zip.disabled, "zip button is disabled until a profile exists")
	check(is_equal_approx((screen.find_child("Step2", true, false) as Control).modulate.a, 0.45), "step 2 is greyed")
	check_equal((screen.get_node("%NewProfile") as Button).text, "New profile…", "step 1 opener")
	check_equal((screen.get_node("%Create") as Button).text, "Create profile", "one primary button")
	check((screen.get_node("%Create") as Button).pressed.is_connected(card._create_selected), "Create profile runs the create action")
	check((screen.get_node("%FirstName") as Control).is_inside_tree(), "the scene's own controls are still in the tree and found by name")
	card.picks.set_keys(["mods:Leaf"] as Array[String])
	card.update()
	check_equal(card.layout.active, 1, "step 2 is active once something is picked")
	check((screen.get_node("%AddFromSteam") as Control).is_visible_in_tree(), "the current step 2 shows its controls")
	check(not (screen.get_node("%NewProfile") as Control).is_visible_in_tree(), "the done step 1 shows none")
	screen.free()
	_finish(model)


func test_picked_mods_leave_the_list_and_come_back_when_removed() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	var picker: FirstRunPicker = screen.first_run_card.picker
	picker.open(model, ["mods:Leaf"] as Array[String], ChainParents.new())
	var available: Node = picker.find_child("Available", true, false)
	var shown: int = 0
	for row: Node in available.get_children():
		shown += 1 if (row as Control).visible else 0
	check_equal(shown, available.get_child_count() - 1, "the picked mod is not listed again (v7: only under YOUR PICKS)")
	picker.picks.remove("mods:Leaf")
	shown = 0
	for row: Node in available.get_children():
		shown += 1 if (row as Control).visible else 0
	check_equal(shown, available.get_child_count(), "unpicking puts it back in the list")
	picker.hide()
	screen.free()
	_finish(model)


func test_picker_list_tiles_get_their_initials_without_an_icon_store() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	var picker: FirstRunPicker = screen.first_run_card.picker
	picker.open(model, [] as Array[String], ChainParents.new())
	var row: Node = picker.find_child("Available", true, false).get_child(0)
	var picture: TextureRect = row.find_child("Picture", true, false) as TextureRect
	var before: Texture2D = picture.texture
	var key: String = (row.get_child(0) as CheckBox).tooltip_text
	picker._tiles.tile_ready.emit(key, ModIconStore.SMALL)
	check(picture.texture != null, "the list tile has a picture")
	check(before != null, "and had one before the letters arrived")
	picker.hide()
	screen.free()
	_finish(model)


func test_picker_opens_under_its_button() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	var card: FirstRunCard = screen.first_run_card
	var button: Button = screen.get_node("%AddFromSteam") as Button
	var spot: Vector2i = card.picker._below(button)
	var rect: Rect2 = button.get_global_rect()
	var bar: Control = screen.get_node("TopBar") as Control
	check(float(spot.y) >= bar.get_global_rect().end.y, "the popup starts under the top bar, so the bar stays visible")
	check(float(spot.x) <= rect.position.x + 0.5, "and lines up with the button's left edge (or is pushed left to fit)")
	screen.free()
	_finish(model)

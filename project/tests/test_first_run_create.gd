extends OrderTestCase
## First-run: the profile made from the picks keeps the order shown, the empty Steam library, and when the card shows.


func test_create_from_picks_saves_layers_in_the_order_shown() -> void:
	_check_response(20, "clean")
	# Picks [Parent, Leaf]: Parent is #1 (lowest), Leaf is #2 (highest), so the saved layers are [Leaf, Parent].
	var layers: Array[Dictionary] = [{"key": "mods:Leaf", "root": "/mods/leaf"}, {"key": "mods:Parent", "root": "/mods/parent"}]
	var profile: Dictionary = {"id": "fixture", "name": "Mine", "layers": layers, "order_source": "player", "separators": []}
	_draft_responses[5] = {"id": 5, "result": {"profile": profile}}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.check", {"layers": [{"key": "mods:Leaf"}, {"key": "mods:Parent"}], "accepted_warnings": []}, 20)
	_add(plan, "profile.save", {"profile": profile}, 5)
	_add(plan, "profile.list", {}, 9)
	var model: ManagerModel = _open(plan)
	for record: Dictionary in model.records:
		record["root"] = "/mods/leaf" if str(record.get("key")) == "mods:Leaf" else "/mods/parent"
	var screen: ManagerScreen = _screen(model)
	screen.first_run_card.picks.set_keys(["mods:Parent", "mods:Leaf"] as Array[String])
	(screen.get_node("%PicksName") as LineEdit).text = "Mine"
	screen.first_run_card.update()
	(screen.get_node("%CreateFromPicks") as Button).pressed.emit()
	_pump(model)
	check(model.banner.is_empty(), "strict replay proves the saved payload: layers [Leaf, Parent], root filled, order_source player: " + model.banner)
	screen.free()
	_finish(model)


func test_empty_steam_library_shows_zero_and_blocks_add() -> void:
	var model: ManagerModel = _open([])
	model.records.clear()
	var screen: ManagerScreen = _screen(model)
	var picker: FirstRunPicker = screen.first_run_card.picker
	picker.open(model, [] as Array[String], ChainParents.new())
	check_contains((picker.find_child("AvailableHeading", true, false) as Label).text, "(0)", "heading counts zero")
	var add: Button = picker.find_child("PickerAdd", true, false) as Button
	check(add.disabled, "nothing picked: Add is disabled")
	check_equal(add.text, "Add 0 mods", "button says so")
	picker.hide()
	screen.free()
	_finish(model)


func test_card_shown_only_while_no_profile_exists() -> void:
	var empty: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(empty)
	check(empty.first_run and (screen.get_node("%FirstRun") as Control).visible, "no profile: card shown")
	screen.free()
	_finish(empty)
	var existing: ManagerModel = _open([], true)
	screen = _screen(existing)
	check(not existing.first_run and not (screen.get_node("%FirstRun") as Control).visible, "a profile exists: card hidden")
	screen.free()
	_finish(existing)


func test_card_never_shown_before_the_list_has_loaded() -> void:
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1), LayerNames.new(NAMES_PATH))
	check(not model.loaded and not model.first_run, "not connected or no list yet: no card")


func test_skip_does_not_stick_once_a_profile_shows_up_and_goes_again() -> void:
	var plan: Array[Dictionary] = []
	_discovery(plan)
	_list_load(plan)
	_discovery(plan)
	_add(plan, "profile.list", {}, 9)
	var model: ManagerModel = _open(plan)
	model._skipped = true # what Skip sets; the built-in profile save is not part of this flow
	model.first_run = false
	check(not model.first_run, "skipped")
	model.refresh()
	_pump(model)
	check(not model.first_run, "a profile exists now")
	model.refresh()
	_pump(model)
	check(model.first_run, "no profile again after an outside delete: the card is back")
	_finish(model)


func test_guide_folder_uses_add_folder() -> void:
	var model: ManagerModel = _open([], true)
	model.guide_profile_id = str(model.selected.get("id", ""))
	model.guide_step = 2
	model.first_run = true
	var screen: ManagerScreen = _screen(model)
	var picks: Array[int] = [0]
	(screen.get_node("ManualFolders") as ManualFolderController).pick_folder = func() -> void: picks[0] += 1
	var button: Button = screen.get_node("%GuideAddFolder") as Button
	check(button.is_visible_in_tree() and not button.disabled, "step 2 offers Add folder")
	button.pressed.emit()
	check_equal(picks[0], 1, "it opens the folder picker of Add folder")
	screen.free()
	_finish(model)

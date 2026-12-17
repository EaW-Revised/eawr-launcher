extends ManagerTestCase
## Step 1 of the first-run card: `New profile…` opens one name field and one primary button. Several suggestions are plain
## tick rows under the field (human names only, no headings, no internal keys); with one or none the list is hidden.
## Unmodded FoC is built in: it is in the picker from the start and is never a suggestion.


## What a player can read inside `root`: labels, button texts and tooltips, line edit text and placeholders.
static func _visible_text(root: Node) -> String:
	var found: PackedStringArray = PackedStringArray()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
			continue
		if node is Label:
			found.append((node as Label).text)
		elif node is Button:
			found.append((node as Button).text)
			found.append((node as Button).tooltip_text)
		elif node is LinkButton:
			found.append((node as LinkButton).text)
			found.append((node as LinkButton).tooltip_text)
		elif node is LineEdit:
			found.append((node as LineEdit).text)
			found.append((node as LineEdit).placeholder_text)
		stack.append_array(node.get_children())
	return "\n".join(found)


## A model with `count` playable mods (suggestions).
func _with_playables(count: int) -> ManagerModel:
	var model: ManagerModel = _open([])
	for index: int in count:
		model.records.insert(0, {"key": "mods:Extra%d" % index, "name": "Extra %d" % index, "role": "playable"})
	model.changed.emit()
	return model


func _card_text(screen: ManagerScreen) -> String:
	return _visible_text(screen.find_child("Card", true, false))


func _open_step(screen: ManagerScreen) -> void:
	(screen.get_node("%NewProfile") as Button).pressed.emit()


func test_card_starts_with_new_profile_and_no_table() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	check((screen.get_node("%NewProfile") as Button).visible, "step 1 offers New profile…")
	check(not (screen.get_node("%NameStep") as Control).visible, "the name field waits for the click")
	var text: String = _card_text(screen).to_lower()
	check(not text.contains("leaf"), "no leaf key text on the card")
	check(not text.contains("suggested profile"), "no table heading on the card")
	check(screen.find_child("Card", true, false).find_children("*", "Tree", true, false).is_empty(), "no table on the card")
	check(screen.find_child("FirstRunCenter", true, false) is CenterContainer, "the card is still centred")
	screen.free()
	_finish(model)


func test_new_profile_opens_a_prefilled_field_with_one_button_and_no_list() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	_open_step(screen)
	check((screen.get_node("%NameStep") as Control).visible, "the name step opened")
	check(not (screen.get_node("%NewProfile") as Button).visible, "the opener is gone")
	check(not (screen.get_node("%SuggestedScroll") as Control).visible, "no list without suggestions")
	check_equal((screen.get_node("%FirstName") as LineEdit).text, FirstRunCard.DEFAULT_NAME, "the field is prefilled")
	check_equal((screen.get_node("%Create") as Button).text, "Create profile", "the one button")
	check(not (screen.get_node("%Create") as Button).disabled, "and it can act")
	(screen.get_node("%CancelName") as Button).pressed.emit()
	check((screen.get_node("%NewProfile") as Button).visible, "Cancel brings the opener back")
	screen.free()
	_finish(model)


func test_one_suggestion_shows_no_list() -> void:
	var model: ManagerModel = _with_playables(1)
	var screen: ManagerScreen = _screen(model)
	_open_step(screen)
	check(not (screen.get_node("%SuggestedScroll") as Control).visible, "one suggestion: no list")
	screen.free()
	_finish(model)


func test_several_suggestions_are_plain_tick_rows_without_headings_or_leaf_keys() -> void:
	var model: ManagerModel = _with_playables(3)
	var screen: ManagerScreen = _screen(model)
	_open_step(screen)
	var rows: VBoxContainer = screen.get_node("%Suggested") as VBoxContainer
	check_equal(rows.get_child_count(), 3, "three tick rows")
	check((screen.get_node("%SuggestedScroll") as Control).visible, "the list shows with several suggestions")
	for row: Node in rows.get_children():
		check(row is CheckBox, "every row is a plain checkbox")
	var text: String = _card_text(screen).to_lower()
	check_contains(text, "extra 1", "the human name is shown")
	check(not text.contains("leaf"), "no leaf key text, no column header")
	check(not text.contains("mods:extra"), "no internal key shown")
	var create: Button = screen.get_node("%Create") as Button
	check_equal(create.text, "Create profile", "nothing ticked: one empty profile")
	(rows.get_child(0) as CheckBox).button_pressed = true
	check_equal(create.text, "Create profile", "one ticked: one profile")
	check_equal((screen.get_node("%FirstName") as LineEdit).text, (rows.get_child(0) as CheckBox).text, "the field follows the one ticked row")
	(rows.get_child(1) as CheckBox).button_pressed = true
	check_equal(create.text, "Create 2 profiles", "count of the ticked rows")
	check(not (screen.get_node("%FirstName") as LineEdit).editable, "the name field waits while several are ticked")
	check_equal((screen.get_node("%FirstName") as LineEdit).text, "", "and shows no stale name")
	check_contains((screen.get_node("%FirstName") as LineEdit).placeholder_text, "mod", "but says where the names come from")
	(rows.get_child(2) as CheckBox).button_pressed = true
	check_equal(create.text, "Create 3 profiles", "the count follows the ticks")
	screen.free()
	_finish(model)


func test_rows_scroll_only_above_six() -> void:
	for count: int in [2, 6, 7]:
		var model: ManagerModel = _with_playables(count)
		var screen: ManagerScreen = _screen(model)
		_open_step(screen)
		var scroll: ScrollContainer = screen.get_node("%SuggestedScroll") as ScrollContainer
		var expected: int = ScrollContainer.SCROLL_MODE_AUTO if count > FirstRunCard.SCROLL_ABOVE else ScrollContainer.SCROLL_MODE_DISABLED
		check_equal(scroll.vertical_scroll_mode, expected, "%d rows" % count)
		screen.free()
		_finish(model)


func test_empty_or_clashing_name_says_so_and_creates_nothing() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	_open_step(screen)
	var field: LineEdit = screen.get_node("%FirstName") as LineEdit
	var error: Label = screen.get_node("%NameError") as Label
	var create: Button = screen.get_node("%Create") as Button
	check(not error.visible, "no message at first")
	field.text = "  "
	field.text_changed.emit(field.text)
	create.pressed.emit()
	check(error.visible, "an empty name gets an inline message")
	check_contains(error.text, "name", "wording")
	check(not model.busy, "nothing was started")
	field.text = "unmodded foc"
	field.text_changed.emit(field.text)
	check(not error.visible, "typing clears the message")
	create.pressed.emit()
	check(error.visible, "a taken name gets an inline message (the built-in profile owns Unmodded FoC)")
	check_contains(error.text, "already exists", "wording")
	check(not model.busy, "nothing was started for a clash")
	screen.free()
	_finish(model)


func test_new_profile_creates_and_selects_a_profile_with_the_typed_name() -> void:
	var profile: Dictionary = {"id": "typed", "name": "My own name", "layers": []}
	_draft_responses[5] = {"id": 5, "result": {"profile": profile}}
	_draft_responses[6] = {"id": 6, "result": {"profiles": [{"id": "typed", "name": "My own name", "status": "ok"}]}}
	_draft_responses[7] = {"id": 7, "result": {"profile": profile, "rows": [], "status": "ok"}}
	var plan: Array[Dictionary] = []
	_add(plan, "profile.save", {"profile": profile}, 5)
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "typed"}, 7)
	var model: ManagerModel = _open(plan)
	model.profile_id_factory = func() -> String: return "typed"
	var screen: ManagerScreen = _screen(model)
	_open_step(screen)
	var field: LineEdit = screen.get_node("%FirstName") as LineEdit
	field.text = "My own name"
	field.text_changed.emit(field.text)
	(screen.get_node("%Create") as Button).pressed.emit()
	_pump(model)
	check(model.first_run and model.guide_step == 2, "the guide advances to add a mod")
	check_equal(model.selected, profile, "the new profile is selected")
	check_equal(model.user_profiles().size(), 1, "one profile of the player")
	screen.free()
	_finish(model)


func test_unmodded_foc_is_built_in_and_the_card_ignores_it() -> void:
	var model: ManagerModel = _open([])
	check_equal(model.profiles.size(), 1, "an empty store still lists one profile")
	check_equal(str(model.profiles[0].get("name")), "Unmodded FoC", "Unmodded FoC")
	check_equal(str(model.profiles[0].get("id")), ManagerState.BUILTIN_ID, "with its fixed id")
	check(model.user_profiles().is_empty(), "it is not one of the profiles the player made")
	check(model.first_run, "so the card shows")
	var screen: ManagerScreen = _screen(model)
	check_equal((screen.get_node("%ProfilePicker") as OptionButton).get_item_text(0), "Unmodded FoC - ready", "the picker lists it on the card")
	screen.free()
	_finish(model)


func test_built_in_profile_cannot_be_renamed_or_deleted_or_given_mods() -> void:
	var model: ManagerModel = _open([])
	model.selected = {"id": ManagerState.BUILTIN_ID, "name": "Unmodded FoC", "layers": []}
	model.rename_profile("Other")
	model.delete_profile()
	check(not model.busy, "rename and delete do nothing")
	model._save({"id": ManagerState.BUILTIN_ID, "name": "Unmodded FoC", "layers": [{"key": "mods:Leaf", "root": "x"}]})
	check_contains(model.banner, "no mods", "mods cannot be added to it")
	check(not model.busy, "nothing was sent")
	model.selected = {}
	_finish(model)


func test_no_skip_link_on_the_card() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	check(screen.get_node_or_null("%Skip") == null, "no skip node")
	check(not _card_text(screen).contains("Just play"), "v7 draws no link: Unmodded FoC is in the Profile picker")
	check(screen.find_child("Card", true, false).find_children("*", "LinkButton", true, false).is_empty(), "no link on the card")
	screen.free()
	_finish(model)


func test_waiting_steps_show_only_number_title_and_line() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	for step: String in ["Step2", "Step3"]:
		var block: Control = screen.find_child(step, true, false) as Control
		check(block.find_children("*", "BaseButton", true, false).filter(func(node: Node) -> bool: return (node as Control).is_visible_in_tree()).is_empty(), step + " shows no buttons while step 1 is current")
		check(block.find_children("*", "LineEdit", true, false).filter(func(node: Node) -> bool: return (node as Control).is_visible_in_tree()).is_empty(), step + " shows no name field")
	for node_name: String in ["PicksName", "AddFromSteam", "AddFromZip", "CreateFromPicks"]:
		check(not (screen.get_node("%" + node_name) as Control).is_visible_in_tree(), node_name + " is hidden while step 1 is current")
	var text: String = _card_text(screen)
	check_contains(text, "Pick a name. A profile is one saved set of mods.", "one suggestion or none: step 1 does not mention ticking")
	check_contains(text, "Pick from the mods already on this PC (Steam Workshop + game Mods folder), or add a zip or a folder.", "v7 step 2 line")
	check_contains(text, "Start Empire at War with your mods.", "v7 step 3 line")
	check_contains(text, "Three quick steps to your first game.", "v7 lead")
	screen.free()
	_finish(model)


func test_step_one_mentions_ticking_only_with_several_suggestions() -> void:
	var model: ManagerModel = _with_playables(2)
	var screen: ManagerScreen = _screen(model)
	check_contains(_card_text(screen), "Pick a name, or tick the suggested profiles below. A profile is one saved set of mods.", "v7 line with tick rows")
	screen.free()
	_finish(model)


func test_built_in_rename_and_delete_say_why_once_and_send_nothing() -> void:
	for action: String in ["rename", "delete"]:
		var model: ManagerModel = _open([])
		var screen: ManagerScreen = _screen(model)
		model.selected = {"id": ManagerState.BUILTIN_ID, "name": "Unmodded FoC", "layers": []}
		model.changed.emit()
		var popup: PopupMenu = (screen.get_node("%ProfileMenu") as MenuButton).get_popup()
		for key: String in [TopMenus.RENAME, TopMenus.DELETE]:
			check(screen.menus.is_disabled(key), key + " stays disabled for the built-in profile")
		for index: int in popup.item_count:
			if popup.get_item_text(index) in ["Rename…", "Delete…"]:
				check_equal(popup.get_item_tooltip(index), "Unmodded FoC is built in. It cannot be renamed or deleted.", popup.get_item_text(index) + " tooltip")
		if action == "rename":
			model.rename_profile("Other")
		else:
			model.delete_profile()
		check_equal(model.banner.count("Unmodded FoC is built in. It cannot be renamed or deleted."), 1, action + ": the sentence shows once")
		check(not model.busy, action + ": nothing is sent")
		check_equal(model.client.pending_count(), 0, action + ": no request waits")
		model.selected = {}
		screen.free()
		_finish(model)


func test_a_save_error_is_shown_once() -> void:
	var model: ManagerModel = _open([])
	var diagnostic: Dictionary = {"code": "EAWR-MODS-0106", "message": "Cannot atomically replace profile x"}
	model._failed(-1, "profile.save", "EAWR-MODS-SVC-0005", "Cannot atomically replace profile x", {"diagnostics": [diagnostic]})
	check_equal(model.banner.count("Cannot atomically replace"), 1, "the service message appears once")
	check(not model.busy, "the card stays usable")
	_finish(model)


func test_guide_tracks_mod_skip_and_dismiss() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	model.guide_profile_id = "new"
	model.guide_step = 2
	model.selected = {"id": "new", "layers": [{"key": "base:foc"}, {"key": "builtin:revised"}]}
	model._update_guide_mods()
	check_equal(model.guide_step, 2, "built-in layers do not complete add a mod")
	var layers: Array = model.selected["layers"]
	layers.append({"key": "mods:Example"})
	model._update_guide_mods()
	check_equal(model.guide_step, 3, "a mod advances to play")
	model.changed.emit()
	check((screen.get_node("%FirstRun") as Control).visible, "guide remains visible")
	model.guide_next()
	check(not model.first_run, "dismiss completes the guide")
	model.first_run = true
	model.guide_step = 2
	model.guide_next()
	check_equal(model.guide_step, 3, "skip advances to play")
	check((screen.get_node("%GuidePlay") as Button).is_visible_in_tree(), "the guide offers Play")
	screen.free()
	_finish(model)


func test_adding_a_mod_advances_guide_before_save() -> void:
	var model: ManagerModel = _open([], true)
	model.selected["layers"] = []
	model.guide_profile_id = str(model.selected.get("id", ""))
	model.guide_step = 2
	model.first_run = true
	var screen: ManagerScreen = _screen(model)
	var order: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	order.add_layer({"key": "mods:New", "root": "/mods/new"})
	check(order.dirty, "adding a mod leaves an unsaved draft")
	check_equal(model.guide_step, 3, "adding a mod advances to play before save")
	check((screen.get_node("%GuidePlay") as Button).disabled, "Play waits for the save")
	screen.free()
	_finish(model)


func test_guide_picker_lists_and_adds_installed_mods() -> void:
	var model: ManagerModel = _open([], true)
	model.guide_profile_id = str(model.selected.get("id", ""))
	model.guide_step = 2
	model.first_run = true
	model.records = [{"key": "workshop:101", "kind": "workshop", "name": "Steam mod", "root": "/workshop/101"}, {"key": "mods:Folder", "kind": "mods-folder", "name": "Folder mod", "root": "/mods/folder"}]
	var screen: ManagerScreen = _screen(model)
	var picker: FirstRunPicker = screen.first_run_card.picker
	picker.open(model, [] as Array[String], ChainParents.new())
	check_equal(picker._installed().size(), 2, "Workshop and Mods folder are listed")
	picker.accepted.emit(["mods:Folder"] as Array[String])
	var order: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	check(ManagerModel.rows(order.draft.get("layers")).any(func(layer: Dictionary) -> bool: return layer.get("key") == "mods:Folder"), "selection adds to the current profile")
	check_equal(model.guide_step, 3, "adding completes step 2")
	check((screen.get_node("%GuidePlay") as Control).is_visible_in_tree(), "step 3 offers Play")
	screen.free()
	_finish(model)


func test_guide_zip_adds_the_import_to_current_profile() -> void:
	var model: ManagerModel = _open([], true)
	model.guide_profile_id = str(model.selected.get("id", ""))
	model.guide_step = 2
	model.first_run = true
	var screen: ManagerScreen = _screen(model)
	var importer: ZipImportController = screen.get_node("ZipImport") as ZipImportController
	check((screen.get_node("%AddFromZip") as Button).pressed.is_connected(importer.request), "guide uses the zip flow")
	importer._added = {"name": "Archive", "path": "/mods/archive"}
	importer._add_to_profile()
	var order: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	check(ManagerModel.rows(order.draft.get("layers")).any(func(layer: Dictionary) -> bool: return layer.get("key") == "mods:Archive"), "zip is added to the current profile")
	check_equal(model.guide_step, 3, "zip advances the guide")
	screen.free()
	_finish(model)


func test_skip_intros_checkbox_follows_selected_profile() -> void:
	var model: ManagerModel = _open([], true)
	model.selected["launch"] = {"frame_rate_limit": 60, "skip_intros": true}
	var screen: ManagerScreen = _screen(model)
	var box: CheckBox = screen.get_node("%SkipIntros") as CheckBox
	check(box.button_pressed, "saved option is on for this profile")
	model.selected = {"id": "second", "name": "Second", "layers": [], "launch": {"frame_rate_limit": 60}}
	model.changed.emit()
	check(not box.button_pressed, "another profile defaults to off")
	screen.free()
	_finish(model)


func test_guide_play_invokes_the_existing_play_action() -> void:
	var model: ManagerModel = _open([], true)
	model.guide_profile_id = str(model.selected.get("id", ""))
	model.guide_step = 3
	model.first_run = true
	var screen: ManagerScreen = _screen(model)
	var calls: Array[int] = []
	(screen.get_node("%Play") as Button).pressed.connect(func() -> void: calls.append(1))
	model.busy = true
	(screen.get_node("%GuidePlay") as Button).pressed.emit()
	check_equal(calls.size(), 1, "guide Play invokes the normal Play action")
	model.busy = false
	screen.free()
	_finish(model)


func test_guide_can_review_an_order_the_service_cannot_save() -> void:
	var model: ManagerModel = _open([], true)
	model.guide_step = 3
	model.first_run = true
	var screen: ManagerScreen = _screen(model)
	var order: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	order.dirty = true
	model.order_check.note = "Review the order."
	screen.render()
	var review: Button = screen.get_node("%GuideReview") as Button
	check(review.is_visible_in_tree(), "the player can review a blocked save")
	review.pressed.emit()
	check(not (screen.get_node("%FirstRun") as Control).visible and order.dirty, "the order editor opens with its draft intact")
	screen.free()
	_finish(model)

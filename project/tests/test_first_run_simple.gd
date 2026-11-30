extends ManagerTestCase
## Step 1 of the first-run card is one name field and one primary button. Several suggestions are plain tick rows under
## the field (human names only, no headings, no internal keys); with one suggestion the list is hidden.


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


## A model with `count` playable mods on top of the always-there "Unmodded FoC" suggestion.
func _with_playables(count: int) -> ManagerModel:
	var model: ManagerModel = _open([])
	for index: int in count:
		model.records.insert(0, {"key": "mods:Extra%d" % index, "name": "Extra %d" % index, "role": "playable"})
	model.changed.emit()
	return model


func _card_text(screen: ManagerScreen) -> String:
	return _visible_text(screen.find_child("Card", true, false))


func test_one_suggestion_shows_a_prefilled_field_and_no_list() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	check_equal(model.suggestions().size(), 1, "the fixture has one suggestion")
	check(not (screen.get_node("%SuggestedScroll") as Control).visible, "no list with one suggestion")
	check_equal((screen.get_node("%FirstName") as LineEdit).text, "Unmodded FoC", "the field holds the suggestion's name")
	check_equal((screen.get_node("%Create") as Button).text, "Create profile", "the one button")
	check(not (screen.get_node("%Create") as Button).disabled, "and it can act")
	var text: String = _card_text(screen).to_lower()
	check(not text.contains("leaf"), "no leaf key text on the card")
	check(not text.contains("suggested profile"), "no table heading on the card")
	check(screen.find_children("*", "Tree", true, false).is_empty(), "no table on the screen")
	check(screen.find_child("FirstRunCenter", true, false) is CenterContainer, "the card is still centred")
	screen.free()
	_finish(model)


func test_several_suggestions_are_plain_tick_rows_without_headings_or_leaf_keys() -> void:
	var model: ManagerModel = _with_playables(2)
	var screen: ManagerScreen = _screen(model)
	var rows: VBoxContainer = screen.get_node("%Suggested") as VBoxContainer
	check_equal(rows.get_child_count(), 3, "three tick rows")
	check((screen.get_node("%SuggestedScroll") as Control).visible, "the list shows with several suggestions")
	for row: Node in rows.get_children():
		check(row is CheckBox, "every row is a plain checkbox")
	var text: String = _card_text(screen).to_lower()
	check_contains(text, "extra 0", "the human name is shown")
	check(not text.contains("leaf"), "no leaf key text, no column header")
	check(not text.contains("mods:extra"), "no internal key shown")
	check((rows.get_child(0) as CheckBox).button_pressed, "the first row is ticked, as the field says")
	var create: Button = screen.get_node("%Create") as Button
	check_equal(create.text, "Create profile", "one ticked: one profile")
	(rows.get_child(1) as CheckBox).button_pressed = true
	check_equal(create.text, "Create 2 profiles", "count of the ticked rows")
	check(not (screen.get_node("%FirstName") as LineEdit).editable, "the name field waits while several are ticked")
	(rows.get_child(2) as CheckBox).button_pressed = true
	check_equal(create.text, "Create 3 profiles", "the count follows the ticks")
	for index: int in 3:
		(rows.get_child(index) as CheckBox).button_pressed = false
	check(create.disabled, "nothing ticked, nothing to create")
	(rows.get_child(1) as CheckBox).button_pressed = true
	check_equal((screen.get_node("%FirstName") as LineEdit).text, "Extra 1", "the field follows the one ticked row")
	screen.free()
	_finish(model)


func test_rows_scroll_only_above_six() -> void:
	for count: int in [2, 5, 6]:
		var model: ManagerModel = _with_playables(count)
		var screen: ManagerScreen = _screen(model)
		var scroll: ScrollContainer = screen.get_node("%SuggestedScroll") as ScrollContainer
		var rows: int = count + 1
		var expected: int = ScrollContainer.SCROLL_MODE_AUTO if rows > FirstRunCard.SCROLL_ABOVE else ScrollContainer.SCROLL_MODE_DISABLED
		check_equal(scroll.vertical_scroll_mode, expected, "%d rows" % rows)
		screen.free()
		_finish(model)


func test_empty_or_clashing_name_says_so_and_creates_nothing() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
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
	field.text = "Unmodded FoC"
	field.text_changed.emit(field.text)
	check(not error.visible, "typing clears the message")
	model.profiles.append({"id": "other", "name": "unmodded foc"})
	create.pressed.emit()
	check(error.visible, "a clashing name gets an inline message")
	check_contains(error.text, "already exists", "wording")
	check(not model.busy, "nothing was started for a clash")
	model.profiles.clear()
	screen.free()
	_finish(model)


func test_create_profile_uses_the_typed_name() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	var field: LineEdit = screen.get_node("%FirstName") as LineEdit
	field.text = "My own name"
	field.text_changed.emit(field.text)
	(screen.get_node("%Create") as Button).pressed.emit()
	check(model.busy, "creation started")
	check_equal(str(model._creation_queue[0].get("name")), "My own name", "the typed name, not the suggestion's")
	screen.free()
	model.client.shutdown()


func test_skip_link_runs_the_skip_path() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _screen(model)
	var skip: LinkButton = screen.get_node("%Skip") as LinkButton
	check_equal(skip.text, "Set up profiles myself", "small secondary link")
	check(model.first_run, "the card shows while no profile exists")
	skip.pressed.emit()
	check(not model.first_run, "the link leaves the card")
	screen.free()
	_finish(model)

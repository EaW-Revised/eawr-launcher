extends DiffTestCase
## game#10301: what the diff window shows for each kind of file, and which copies it puts side by side.


func _text(path: String, row: String, state: String, text: String, archive: Variant = null) -> void:
	service.add_copy(path, row, state, text.to_utf8_buffer(), archive)


func _show(path: String, row: String) -> void:
	actions.open(path, row)
	pump()


func test_text_compares_the_used_copy_with_the_next_weaker_one() -> void:
	open_actions()
	_text("data/x.lua", "mods:A1", "used", "a = 2\nb = 1\n")
	_text("data/x.lua", "mods:B1", "overridden", "a = 1\nb = 1\n")
	_text("data/x.lua", "expansion", "overridden", "a = 0\n", "Config.meg")
	_show("data/x.lua", "mods:A1")
	var other: OptionButton = node("Other") as OptionButton
	check_equal(other.selected, 0, "next weaker copy")
	check_contains(other.get_item_text(0), "Overridden: ", "labelled")
	check_contains(other.get_item_text(1), "Forces of Corruption (inside Config.meg)", "the archive is named")
	check_contains((node("UsedName") as MiddleLabel).full_text, "Used: ", "used side named")
	check_contains(text_of("Count"), "+1 line[/color] / ", "singular line counts")
	other.select(1)
	other.item_selected.emit(1)
	pump()
	check_contains(text_of("Count"), "+2 lines", "another copy picked")
	close_actions()


func test_formatting_only_says_no_functional_differences() -> void:
	open_actions()
	_text("data/x.lua", "mods:A1", "used", "a = 1 -- new\r\n")
	_text("data/x.lua", "mods:B1", "overridden", "a=1\n")
	_show("data/x.lua", "mods:B1")
	check_equal(text_of("Count"), "No functional differences", "layout and comments")
	check((node("NextChange") as Button).disabled, "nothing to step to")
	var comments: CheckBox = node("Comments") as CheckBox
	comments.button_pressed = true
	pump()
	check_contains(text_of("Count"), "+1 line", "comment changes on request")
	close_actions()


func test_identical_single_and_binary_copies() -> void:
	open_actions()
	_text("data/same.xml", "mods:A1", "used", "<a/>")
	_text("data/same.xml", "mods:B1", "overridden", "<a/>")
	_show("data/same.xml", "mods:A1")
	check_equal(text_of("Count"), "The two copies are identical.", "identical")
	_text("data/only.txt", "mods:A1", "used", "one\ntwo\n")
	_show("data/only.txt", "mods:A1")
	check_contains(text_of("Note"), "has this file: plain view.", "single copy")
	check(not (node("Sides") as Control).visible, "nothing to pick")
	service.add_copy("data/a.dds", "mods:A1", "used", PackedByteArray([1, 2, 3]))
	service.add_copy("data/a.dds", "mods:B1", "overridden", PackedByteArray([1, 2]))
	_show("data/a.dds", "mods:A1")
	check_contains(text_of("Note"), "Not a text file. ", "binary")
	check_contains(text_of("Note"), "Different.", "sizes and identity")
	service.add_copy("data/raw.bin", "mods:A1", "used", PackedByteArray([0, 1]))
	_show("data/raw.bin", "mods:A1")
	check_contains(text_of("Note"), "Not a text file. ", "an unknown name is judged by its content")
	close_actions()


func test_string_tables_show_keys_with_a_filter() -> void:
	open_actions()
	var used: String = service.add_copy("data/text.dat", "mods:A1", "used", PackedByteArray([1]))
	var other: String = service.add_copy("data/text.dat", "mods:B1", "overridden", PackedByteArray([2]))
	service.copy_of(used)["strings"] = [["TEXT_A", "new"], ["TEXT_B", "added"]]
	service.copy_of(other)["strings"] = [["TEXT_A", "old"]]
	_show("data/text.dat", "mods:A1")
	check_equal(text_of("Count"), "1 keys added, 0 removed, 1 changed", "counts")
	var panes: DiffPanes = node("Panes") as DiffPanes
	check_equal(panes.right.text, "TEXT_A = new\nTEXT_B = added", "used side")
	check_equal(panes.left.text, "TEXT_A = old\n", "other side")
	var filter: LineEdit = node("Filter") as LineEdit
	filter.text = "added"
	filter.text_changed.emit("added")
	check_equal(panes.right.text, "TEXT_B = added", "filtered")
	check_contains(text_of("Note"), "your own .dat tool", "read only")
	close_actions()


func test_a_sound_plays_a_temporary_copy() -> void:
	open_actions()
	service.add_copy("data/audio/a.wav", "mods:A1", "used", "used".to_utf8_buffer())
	service.add_copy("data/audio/a.wav", "mods:B1", "overridden", "other".to_utf8_buffer(), "Sfx.meg")
	_show("data/audio/a.wav", "mods:A1")
	check_equal(opened.size(), 1, "double-click plays")
	check_contains(opened[0], "a.wav", "keeps the name")
	check_equal(FileAccess.get_file_as_string(opened[0]), "used", "the used copy")
	(node("PlayOther") as Button).pressed.emit()
	pump()
	check_equal(FileAccess.get_file_as_string(opened[1]), "other", "the other copy")
	check_contains(messages[messages.size() - 1], "Opened the other copy", "said")
	close_actions()


func test_toggling_comments_while_reading_and_a_nul_byte() -> void:
	open_actions()
	_text("data/x.lua", "mods:A1", "used", "a = 2\n")
	_text("data/x.lua", "mods:B1", "overridden", "a = 1\n")
	actions.open("data/x.lua", "mods:A1")
	model.client.poll()
	(node("Comments") as CheckBox).button_pressed = true
	pump()
	check_contains(text_of("Count"), "+1 line", "compared once both copies arrived")
	service.add_copy("data/nul.lua", "mods:A1", "used", PackedByteArray([97, 0, 98]))
	service.add_copy("data/nul.lua", "mods:B1", "overridden", PackedByteArray([97, 0, 99]))
	_show("data/nul.lua", "mods:A1")
	check_contains(text_of("Note"), "Not a text file. ", "a NUL byte makes it binary")
	close_actions()


func test_the_window_stays_inside_a_small_pop_out() -> void:
	open_actions()
	var window: DiffWindow = actions.window
	window.size = Vector2i(1180, 720)
	window.position = Vector2i(900, 500)
	window.fit(Vector2(1000, 700))
	check(window.size.x <= 1000 - DiffWindow.MARGIN and window.size.y <= 700 - DiffWindow.MARGIN, "smaller than the pop-out")
	check(window.position.x + window.size.x <= 1000 and window.position.y + window.size.y <= 700, "inside it")
	window.fit(Vector2(300, 200))
	check_equal(window.min_size, Vector2i(276, 200), "a tiny host lowers the minimum size")
	close_actions()

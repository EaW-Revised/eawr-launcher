extends ManagerTestCase
## v7 fix wave C (2026-11-30): the service problem is one red bar, the zip result is a green bar (failure: red),
## About has no title bar and monospace values, and its release notes show the newest version first.


func _bar_fill(bar: Control) -> Color:
	var style: StyleBoxFlat = bar.get_theme_stylebox("panel") as StyleBoxFlat
	return style.bg_color if style != null else Color(0, 0, 0, 0)


func test_service_down_is_one_red_bar_and_copy_has_the_code_and_log() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	model.show_service_down("EAWR-MODS-CLI-0004: the service stopped (service log: last line)", "user-data/launcher/launcher.log")
	screen.render()
	var banner: Label = screen.get_node("%Banner") as Label
	var bar: PanelContainer = screen.get_node("BannerBar") as PanelContainer
	check_equal(banner.text, ManagerState.SERVICE_DOWN, "v7 prob text, once")
	check(not banner.text.contains("EAWR-MODS-CLI-0004"), "the code is not repeated in the bar")
	check(bar.visible, "the bar shows")
	check_equal(_bar_fill(bar), NoticeStyle.FILL[NoticeStyle.ERROR], "red bar")
	check((screen.get_node("%CopyBanner") as Button).visible, "Copy next to it")
	check(ManagerBanner.is_problem(model, banner.text), "the banner is the problem")
	check_contains(model.problem_copy, "EAWR-MODS-CLI-0004", "Copy takes the code")
	check_contains(model.problem_copy, "Log: user-data", "Copy takes the log path")
	check(not model.problem_copy.contains("/"), "the log path in Windows form")
	var found: int = screen.get_node("Installed").get_index()
	check(screen.get_node("BannerBar").get_index() in [found + 1, found + 2], "under the found line (after the zip bar's slot)")
	model.show_error("Cleaned 0 stopped instance folder(s).")
	screen.render()
	check(bar.get_theme_stylebox("panel") is StyleBoxEmpty, "a plain message keeps the plain look")
	screen.free()
	_finish(model)


func test_zip_result_is_a_green_bar_and_a_failure_a_red_one() -> void:
	var base: String = ProjectSettings.globalize_path("user://zip-v7-bars-test")
	UpdateStore.remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var controller: ZipImportController = screen.get_node("ZipImport") as ZipImportController
	model.game = {"root": base.path_join("game")}
	controller.sync()
	var zip: String = base.path_join("RaW.zip")
	ZipFixture.write(zip, [{"name": "Data/a.xml", "data": "x"}])
	controller.open_zip(zip)
	controller.wait_for_finish()
	screen.render()
	check(controller.result_line.visible, "result bar shown")
	check_equal(_bar_fill(controller.result_line), NoticeStyle.FILL[NoticeStyle.OK], "green bar")
	check_equal(controller.folder_button.get_parent(), controller.result_label.get_parent(), "Show folder on the same line")
	check_equal(controller.result_line.get_index(), screen.get_node("Installed").get_index() + 1, "under the found line")
	var broken: String = base.path_join("broken.zip")
	ZipFixture.write(broken, [{"name": "readme.txt", "data": "x"}])
	controller.open_zip(broken)
	screen.render()
	check(not controller.result_line.visible, "the green bar goes")
	var banner: Label = screen.get_node("%Banner") as Label
	check_contains(banner.text, "no Data folder or modinfo.json found. Nothing was added.", "today's clearer wording")
	check_equal(_bar_fill(screen.get_node("BannerBar") as Control), NoticeStyle.FILL[NoticeStyle.ERROR], "red bar")
	check((screen.get_node("%CopyBanner") as Button).visible, "Copy on the failure bar")
	screen.free()
	_finish(model)
	UpdateStore.remove_tree(base)


func test_release_notes_show_the_newest_version_with_show_all() -> void:
	var notes: String = "0.3.11\n# EaW Revised v0.3.11\n- one\n- two\n# EaW Revised v0.3.10\n- older"
	check_equal(ReleaseNotesBox.newest(notes), "0.3.11\n# EaW Revised v0.3.11\n- one\n- two", "cut at the older version")
	var long_notes: String = "# v1\n" + "\n".join(PackedStringArray(["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"]))
	check_equal(ReleaseNotesBox.newest(long_notes).split("\n").size(), ReleaseNotesBox.PREVIEW_LINES, "at most the preview lines")
	check_equal(ReleaseNotesBox.newest("short\nnotes"), "short\nnotes", "short notes stay whole")
	var box: ReleaseNotesBox = ReleaseNotesBox.new()
	box.text = notes
	check_equal(box.text, notes, "the full text is kept")
	check(not box.shown_text().contains("older"), "the older version is folded away")
	check((box.get_node("ShowAll") as LinkButton).visible, "Show all offered")
	box.show_all()
	check_equal(box.shown_text(), notes, "Show all shows everything")
	check(not (box.get_node("ShowAll") as LinkButton).visible, "and hides the link")
	box.text = ""
	check(not box.visible, "no notes, no box")
	box.free()


func test_about_has_no_title_bar_and_monospace_values() -> void:
	var work: String = UpdateFixture.temp_dir("about-v7")
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work.path_join("updates")), download)
	client.add_child(download)
	var updates: UpdatesPanel = UpdatesPanel.new(client)
	var about: AboutPanel = AboutPanel.new()
	about.bind(updates)
	# In the tree, so the updates panel's _ready parents its dialogs and the client (freed with the panel below).
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(about)
	check(about.borderless, "no separate title bar (as z3)")
	var value: Label = about.value_label("Game build")
	check(value != null, "the Game build value exists")
	if value != null:
		check(value.get_theme_font("font") is SystemFont, "values in monospace")
	about.free()  # frees `updates` (bind made it a child) and with it the client and the dialogs

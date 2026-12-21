extends ManagerTestCase
## v7 fix wave C (2026-11-30): the service problem is one red bar, the zip result is a green bar (failure: red),
## About has no title bar and monospace values, and its release notes show the newest version first.


func _bar_fill(bar: Control) -> Color:
	var style: StyleBoxFlat = bar.get_theme_stylebox("panel") as StyleBoxFlat
	return style.bg_color if style != null else Color(0, 0, 0, 0)


func test_service_down_is_one_red_bar_and_copy_has_the_code_and_log() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	model.show_service_down("EAWR-MODS-CLI-0004", "the service stopped (service log: last line)", "user-data/launcher/launcher.log")
	screen.render()
	var banner: Label = screen.get_node("%Banner") as Label
	var bar: PanelContainer = screen.get_node("BannerBar") as PanelContainer
	check_equal(banner.text, ServiceProblem.STOPPED, "v7 prob text, once")
	check(not banner.text.contains("EAWR-MODS-CLI-0004"), "the code is not repeated in the bar")
	check(bar.visible, "the bar shows")
	check_equal(_bar_fill(bar), NoticeStyle.FILL[NoticeStyle.ERROR], "red bar")
	check((screen.get_node("%CopyBanner") as Button).visible, "Copy next to it")
	check(ManagerBanner.is_problem(model, banner.text), "the banner is the problem")
	check_contains(model.problem_copy, "EAWR-MODS-CLI-0004", "Copy takes the code")
	check_contains(model.problem_copy, "Log: user-data", "Copy takes the log path")
	check(not model.problem_copy.contains("/" if OS.get_name() == "Windows" else "\\"), "the log path in the system's form")
	var found: int = screen.get_node("Installed").get_index()
	check(screen.get_node("BannerBar").get_index() in [found + 1, found + 2], "under the found line (after the zip bar's slot)")
	model.show_error("Cleaned 0 stopped instance folder(s).")
	screen.render()
	check(bar.get_theme_stylebox("panel") is StyleBoxEmpty, "a plain message keeps the plain look")
	screen.free()
	_finish(model)


## code -> [bar text, Try again, Open log folder]
func test_each_service_failure_names_its_cause_and_next_step() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var cases: Dictionary = {
		ServiceProtocol.ERR_SERVICE_NOT_FOUND: [ServiceProblem.MISSING, true, false],
		ServiceProtocol.ERR_TRANSPORT_CLOSED: [ServiceProblem.STOPPED, true, true],
		ServiceProtocol.ERR_TIMEOUT: [ServiceProblem.TIMEOUT, true, false],
		ServiceProtocol.ERR_PROTOCOL_MISMATCH: [ServiceProblem.MISMATCH, false, false],
		ServiceProtocol.ERR_MALFORMED_LINE: [ServiceProblem.OTHER, true, true],
	}
	var banner: Label = screen.get_node("%Banner") as Label
	var shown: Label = screen.get_node("%BannerCode") as Label
	for code: String in cases:
		var expected: Array = cases[code]
		var retry: bool = expected[1]
		var log_button: bool = expected[2]
		model.show_service_down(code, "detail", "user-data/launcher/launcher.log")
		screen.render()
		check_equal(banner.text, str(expected[0]), code + " text")
		check_equal(shown.text, code, code + " code in small text")
		check_equal((screen.get_node("%RetryService") as Button).visible, retry, code + " Try again")
		check_equal((screen.get_node("%OpenLogFolder") as Button).visible, log_button, code + " Open log folder")
		check_contains(model.problem_copy, code + ": detail", code + " in Copy")
	model.show_problem("Another problem.")
	screen.render()
	check(not shown.visible, "no code beside another problem")
	check(not (screen.get_node("%RetryService") as Button).visible, "no Try again beside another problem")
	model.service_code = ""
	screen.free()
	_finish(model)


func test_open_log_folder_opens_the_folder_of_the_log() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var opened: Array[String] = []
	screen.shell_open = func(path: String) -> Error:
		opened.append(path)
		return OK
	var folder: String = ProjectSettings.globalize_path("user://")
	model.show_service_down(ServiceProtocol.ERR_TRANSPORT_CLOSED, "gone", folder.path_join("launcher.log"))
	(screen.get_node("%OpenLogFolder") as Button).pressed.emit()
	check_equal(opened.size(), 1, "one folder opened")
	if opened.size() == 1:
		check_equal(opened[0].trim_suffix("/"), folder.trim_suffix("/"), "the log's folder")
	model.service_code = ""
	screen.free()
	_finish(model)


func test_zip_result_is_a_green_bar_and_a_failure_a_red_one() -> void:
	var base: String = ProjectSettings.globalize_path("user://zip-v7-bars-test")
	UpdateStore.remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base)
	var plan: Array[Dictionary] = []
	_searched(plan)
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var controller: ZipImportController = screen.get_node("ZipImport") as ZipImportController
	model.game = {"root": base.path_join("game")}
	controller.sync()
	var zip: String = base.path_join("RaW.zip")
	ZipFixture.write(zip, [{"name": "Data/a.xml", "data": "x"}])
	controller.open_zip(zip)
	controller.wait_for_finish()
	_pump(model) # the search the add starts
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
	about.bind()
	about.add_child(updates)
	# In the tree, so the updates panel's _ready parents its dialogs and the client (freed with the panel below).
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(about)
	check(about.borderless, "no separate title bar (as z3)")
	var value: Label = about.value_label("Game build")
	check(value != null, "the Game build value exists")
	if value != null:
		check(value.get_theme_font("font") is SystemFont, "values in monospace")
	about.free()  # frees `updates` (its child) and with it the client and the dialogs


## A client whose check answers at once with `answer` (no network) and calls `during` while it runs.
class StubCheckClient extends UpdateClient:
	var answer: Dictionary = {}
	var during: Callable = Callable()

	func check(_manual: bool, _now: int = 0) -> Dictionary:
		if during.is_valid():
			during.call()
		if answer.get("update") == true:
			manifest = {"version": "0.3.11"}
		return answer

	func release_notes() -> String:
		return "# EaW Revised v0.3.11\n- new"


## An About panel in the tree around an updates panel with checks off, plus a strip on it to press.
func _off_about(answer: Dictionary) -> Dictionary:
	var work: String = UpdateFixture.temp_dir("about-notes-v7")
	var download: UpdateDownload = UpdateDownload.new()
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	settings.set_enabled(false)
	var client: StubCheckClient = StubCheckClient.new(settings, UpdateStore.new(work.path_join("updates")), download)
	client.add_child(download)
	client.installed_version = "0.3.10"
	client.answer = answer
	var updates: UpdatesPanel = UpdatesPanel.new(client)
	updates.startup_checks_allowed = false
	var about: AboutPanel = AboutPanel.new()
	about.bind()
	about.add_child(updates)
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(about)
	var strip: UpdateStrip = UpdateStrip.new()
	strip.bind(updates)
	return {"about": about, "updates": updates, "client": client, "strip": strip,
		"notes": updates.find_child("ReleaseNotes", true, false) as ReleaseNotesBox}


func _free_parts(parts: Dictionary) -> void:
	var strip: UpdateStrip = parts["strip"]
	var about: AboutPanel = parts["about"]
	strip.free()
	about.free()  # frees the updates panel (its child), the client and the dialogs


func _press_notes(parts: Dictionary) -> Array[String]:
	var seen: Array[String] = []
	var strip: UpdateStrip = parts["strip"]
	var notes: ReleaseNotesBox = parts["notes"]
	var updates: UpdatesPanel = parts["updates"]
	var client: StubCheckClient = parts["client"]
	client.during = func() -> void: seen.append("check (phase %s, strip: %s)" % [updates.phase, UpdateStripSnapshot.strip(updates)["text"]])
	strip.notes_requested.connect(func() -> void: seen.append("about: " + notes.text))
	(strip.find_child("NotesButton", true, false) as Button).pressed.emit()
	return seen


func test_what_is_new_with_checks_off_opens_about_after_the_check_with_its_notes() -> void:
	var parts: Dictionary = _off_about({"ok": true, "error": "", "update": true})
	var seen: Array[String] = _press_notes(parts)
	check_equal(seen.size(), 2, "one check, then About once")
	if seen.size() == 2:
		check(seen[0].begins_with("check (phase checking"), "the check runs first, phase checking")
		check_contains(seen[0], "Checking for updates", "the strip says it is checking")
		check_contains(seen[1], "EaW Revised v0.3.11", "About opens with the notes the check loaded")
	_free_parts(parts)


func test_what_is_new_with_checks_off_and_a_failed_check_shows_the_failure_line() -> void:
	var parts: Dictionary = _off_about({"ok": false, "error": "no connection.", "update": false})
	var seen: Array[String] = _press_notes(parts)
	check_equal(seen.size(), 2, "one check, then About once")
	if seen.size() == 2:
		check_equal(seen[1], "about: Could not check for updates: no connection", "the plain failure line, not empty notes")
	_free_parts(parts)


func test_release_notes_cut_at_the_first_version_heading_under_a_title() -> void:
	var titled: String = "# EaW Revised release notes\n## 0.3.11\n- one\n### Fixes\n- two\n## 0.3.10\n- older"
	check_equal(ReleaseNotesBox.newest(titled), "# EaW Revised release notes\n## 0.3.11\n- one\n### Fixes\n- two",
		"one # title and ## versions: cut at the older version, keep the sub-heading")
	var flat: String = "0.3.11\n# EaW Revised v0.3.11\n- one\n# EaW Revised v0.3.10\n- older"
	check_equal(ReleaseNotesBox.newest(flat), "0.3.11\n# EaW Revised v0.3.11\n- one", "# version headings: cut at the older one")


func test_about_heading_is_bold_and_update_now_is_the_light_button() -> void:
	var parts: Dictionary = _off_about({})
	var about: AboutPanel = parts["about"]
	var heading: Label = about.find_child("Heading", true, false) as Label
	var plain: Label = Label.new()
	about.add_child(plain)
	check(heading != null and heading.get_theme_font("font") == heading.get_theme_font("bold_font", "RichTextLabel"),
		"the heading uses RichTextLabel's bold font")
	check(heading != null and heading.get_theme_font("font") != plain.get_theme_font("font"), "not the plain label font")
	_free_parts(parts)
	check(UpdateStrip.is_primary(UpdateStripModel.ACTION_UPDATE), "Update now is the light button")
	check(not UpdateStrip.is_primary(UpdateStripModel.ACTION_CHECK), "Check now is a normal one")
	check(not UpdateStrip.is_primary(UpdateStripModel.ACTION_NOTES), "What is new is a normal one")


func test_update_strip_follows_transfer_and_verification_signals() -> void:
	var parts: Dictionary = _off_about({})
	var updates: UpdatesPanel = parts["updates"]
	var client: StubCheckClient = parts["client"]
	updates.phase = "verifying"
	client.download.transfer_started.emit()
	client.download.progressed.emit(0.42)
	check_equal(updates.phase, "downloading", "transfer is downloading")
	check_equal(updates.progress, 0.42, "transfer progress")
	client.stager.progressed.emit(0.5)
	check_equal(updates.phase, "verifying", "staging changes the strip to verification")
	check_equal(updates.progress, -1.0, "staging never shows a download percentage")
	updates.cancel_download()
	check(client.download._is_cancelled(), "verification can be cancelled")
	_free_parts(parts)

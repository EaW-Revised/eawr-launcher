extends TestCase
## Issue 119: About has Report a bug and Share an idea under the version lines; both open GitHub in the browser.

const WINDOW: Vector2i = Vector2i(1200, 800)

var _host: Node = null
var _opened: PackedStringArray = PackedStringArray()


func _about(name: String) -> AboutPanel:
	var work: String = UpdateFixture.temp_dir(name)
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work.path_join("updates")), download)
	client.add_child(download)
	var updates: UpdatesPanel = UpdatesPanel.new(client)
	var about: AboutPanel = AboutPanel.new()
	_host = Node.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(_host)
	_host.add_child(about)
	about.bind(updates)
	about.shell_open = func(url: String) -> Error:
		_opened.append(url)
		return OK
	return about


func test_each_button_opens_its_url_through_the_stubbed_opener() -> void:
	var about: AboutPanel = _about("about-links")
	var bug: Button = about.find_child("ReportBug", true, false) as Button
	var idea: Button = about.find_child("ShareIdea", true, false) as Button
	check(bug != null and idea != null, "About has both buttons")
	if bug != null and idea != null:
		check_equal(bug.text, "Report a bug", "label")
		check_equal(idea.text, "Share an idea", "label")
		check_equal(bug.tooltip_text, "Opens GitHub in your browser", "tooltip names where it goes")
		check_equal(idea.tooltip_text, "Opens GitHub in your browser", "tooltip names where it goes")
		check(not bug.flat and not idea.flat, "boxed buttons, like the other v7 secondary buttons")
		bug.pressed.emit()
		check_equal(_opened, PackedStringArray(["https://github.com/EaW-Revised/EaW-Revised/issues/new?template=bug_report.yml"]), "Report a bug")
		idea.pressed.emit()
		check_equal(_opened[1], "https://github.com/EaW-Revised/EaW-Revised/discussions/categories/ideas", "Share an idea")
		var row: Node = bug.get_parent()
		check(row == idea.get_parent() and row is HBoxContainer, "one row of two")
		var grid: Node = about.value_label("Protocol").get_parent()
		check_equal(row.get_index(), grid.get_index() + 1, "the row sits right under the version lines")
	_host.free()


func test_the_notice_link_and_report_a_bug_share_one_constant() -> void:
	check(EawrLinks.BUG_REPORT_URL.begins_with(EawrLinks.ISSUES_URL + "/"), "Report a bug is built from the issues URL")
	check_equal(EawrLinks.ISSUES_URL, "https://github.com/EaW-Revised/EaW-Revised/issues", "the notice's link: the issues page")
	for file: String in ["res://src/manager/mod_notice.gd", "res://src/ui/about_panel.gd"]:
		var source: String = FileAccess.get_file_as_string(file)
		check(not source.contains("github.com"), file + " has no URL of its own")
	check_contains(FileAccess.get_file_as_string("res://src/manager/mod_notice.gd"), "EawrLinks.ISSUES_URL", "the notice uses the constant")
	check_contains(FileAccess.get_file_as_string("res://src/ui/about_panel.gd"), "EawrLinks.BUG_REPORT_URL", "About uses the constant")


## About opens at 640x560 inside a 1200x800 window (HeaderController.open_about); both buttons keep their whole
## label and lie inside the panel.
func test_both_buttons_fit_at_1200x800_without_clipping() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var old_size: Vector2i = tree.root.size
	tree.root.size = WINDOW
	var about: AboutPanel = _about("about-links-layout")
	about.show_info({"game_release": "0.3.8", "engine_build": "abcdef0123456789", "service_version": "0.3.8",
		"protocol": {"major": 1, "minor": 12}}, "connected to the EAWR mods service", "28 Nov 2026")
	about.popup_centered_clamped(Vector2i(640, 560), 0.9)
	check(Rect2i(Vector2i.ZERO, WINDOW).encloses(Rect2i(about.position, about.size)), "About lies inside 1200x800: %s" % Rect2i(about.position, about.size))
	var scroll: ScrollContainer = about.get_child(0) as ScrollContainer
	for pass_index: int in 3:
		_refresh(scroll)
		_sort(scroll)
	var bug: Button = about.find_child("ReportBug", true, false) as Button
	var idea: Button = about.find_child("ShareIdea", true, false) as Button
	var area: Rect2 = Rect2(Vector2.ZERO, scroll.size).grow(0.5)
	var buttons: Array[Button] = [bug, idea]
	for button: Button in buttons:
		var font: Font = button.get_theme_font("font")
		var text_width: float = font.get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size("font_size")).x
		check(button.size.x >= text_width, "%s keeps its whole label: %s < %s" % [button.name, button.size.x, text_width])
		check(button.size.x >= button.get_combined_minimum_size().x - 0.5, "%s is not squeezed below its minimum" % button.name)
		var rect: Rect2 = Rect2(button.global_position - scroll.global_position, button.size)
		check(area.encloses(rect), "%s lies inside the panel: %s in %s" % [button.name, rect, area])
	check(bug.position.x + bug.size.x <= idea.position.x, "side by side, no overlap")
	_host.free()
	tree.root.size = old_size


func _refresh(node: Node) -> void:
	for child: Node in node.get_children():
		_refresh(child)
	if node is Control:
		(node as Control).update_minimum_size()


func _sort(node: Node) -> void:
	if node is Container:
		node.notification(Container.NOTIFICATION_SORT_CHILDREN)
	for child: Node in node.get_children():
		_sort(child)

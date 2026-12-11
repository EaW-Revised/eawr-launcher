extends TestCase
## Issues 119 and 143: Report a bug and Share an idea sit in the header row right before About (not in the About
## dialog); both open GitHub in the browser.

var _host: Node = null
var _opened: PackedStringArray = PackedStringArray()


## A header root with the nodes HeaderController looks up by unique name, as the main scene lays them out.
func _header(width: int) -> Control:
	var root: Control = Control.new()
	root.size = Vector2(width, 200)
	var margin: MarginContainer = MarginContainer.new()
	margin.name = "Margin"
	root.add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.name = "Column"
	margin.add_child(column)
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Header"
	column.add_child(row)
	var logo: TextureRect = TextureRect.new()
	logo.name = "Logo"
	row.add_child(logo)
	var titles: VBoxContainer = VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(titles)
	var problem: VBoxContainer = VBoxContainer.new()
	column.add_child(problem)
	var about: Button = Button.new()
	about.text = "About"
	var parts: Dictionary = {"TitleLabel": [titles, Label.new()], "SubtitleLabel": [titles, Label.new()],
		"AboutButton": [row, about], "Problem": [null, problem], "StatusLabel": [problem, Label.new()]}
	for name: String in parts:
		var holder: Node = parts[name][0]
		var node: Node = parts[name][1]
		node.name = name
		if holder != null:
			holder.add_child(node)
		node.owner = root
		node.unique_name_in_owner = true
	return root


func _updates(name: String) -> UpdatesPanel:
	var work: String = UpdateFixture.temp_dir(name)
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work.path_join("updates")), download)
	client.add_child(download)
	return UpdatesPanel.new(client)


func _setup(name: String, width: int) -> Dictionary:
	_host = Node.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(_host)
	var root: Control = _header(width)
	_host.add_child(root)
	var header: HeaderController = HeaderController.new()
	_host.add_child(header)
	_opened = PackedStringArray()
	header.shell_open = func(url: String) -> Error:
		_opened.append(url)
		return OK
	header.setup(_updates(name), root)
	return {"root": root, "header": header}


func test_the_header_has_both_buttons_before_about_and_each_opens_its_url() -> void:
	var made: Dictionary = _setup("hdr-links", 1200)
	var root: Control = made["root"]
	var bug: Button = root.find_child("ReportBug", true, false) as Button
	var idea: Button = root.find_child("ShareIdea", true, false) as Button
	var discord: Button = root.find_child("Discord", true, false) as Button
	var about: Button = root.get_node("%AboutButton") as Button
	check(bug != null and idea != null and discord != null, "the header has all three link buttons")
	if bug != null and idea != null and discord != null:
		check_equal(bug.text, "Report a bug", "label")
		check_equal(idea.text, "Share an idea", "label")
		check_equal(discord.text, "Discord", "label")
		check_equal(bug.tooltip_text, "Opens GitHub in your browser", "tooltip names where it goes")
		check_equal(idea.tooltip_text, "Opens GitHub in your browser", "tooltip names where it goes")
		check_equal(discord.tooltip_text, "Opens Discord in your browser", "tooltip names where it goes")
		check(not bug.flat and not idea.flat and not discord.flat, "toolbar buttons, boxed like About")
		check(bug.get_parent() == about.get_parent() and idea.get_parent() == about.get_parent() and discord.get_parent() == about.get_parent(), "same row as About")
		var preferences: Button = root.find_child("PreferencesButton", true, false) as Button
		check_equal([bug.get_index(), idea.get_index(), discord.get_index(), preferences.get_index()], [about.get_index() - 4, about.get_index() - 3, about.get_index() - 2, about.get_index() - 1], "order: Report a bug, Share an idea, Discord, Preferences, About")
		bug.pressed.emit()
		check_equal(_opened, PackedStringArray(["https://github.com/EaW-Revised/EaW-Revised/issues/new?template=bug_report.yml"]), "Report a bug")
		idea.pressed.emit()
		check_equal(_opened[1], "https://github.com/EaW-Revised/EaW-Revised/discussions/categories/ideas", "Share an idea")
		discord.pressed.emit()
		check_equal(_opened[2], EawrLinks.DISCORD_URL, "Discord")
	_host.free()


func test_the_about_dialog_no_longer_has_them() -> void:
	var made: Dictionary = _setup("hdr-about", 1200)
	var header: HeaderController = made["header"]
	var about: AboutPanel = header.about_panel()
	check(about.find_child("ReportBug", true, false) == null, "no Report a bug in About")
	check(about.find_child("ShareIdea", true, false) == null, "no Share an idea in About")
	check(about.find_child("LinkRow", true, false) == null, "no link row in About")
	_host.free()


func test_the_notice_link_and_report_a_bug_share_one_constant() -> void:
	check(EawrLinks.BUG_REPORT_URL.begins_with(EawrLinks.ISSUES_URL + "/"), "Report a bug is built from the issues URL")
	check_equal(EawrLinks.ISSUES_URL, "https://github.com/EaW-Revised/EaW-Revised/issues", "the notice's link: the issues page")
	for file: String in ["res://src/manager/mod_notice.gd", "res://src/ui/header_controller.gd"]:
		var source: String = FileAccess.get_file_as_string(file)
		check(not source.contains("github.com"), file + " has no URL of its own")
	check_contains(FileAccess.get_file_as_string("res://src/manager/mod_notice.gd"), "EawrLinks.ISSUES_URL", "the notice uses the constant")
	check_contains(FileAccess.get_file_as_string("res://src/ui/header_controller.gd"), "EawrLinks.BUG_REPORT_URL", "the header uses the constant")


## Lay out the real scene at the minimum window width, including its margins and populated subtitle.
func test_buttons_keep_whole_labels_and_do_not_overlap_when_narrow() -> void:
	_host = Node.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(_host)
	var root: Control = (load("res://main.tscn") as PackedScene).instantiate() as Control
	root.set_script(null)
	_host.add_child(root)
	var client: ModsServiceClient = ModsServiceClient.new(1)
	var model: ManagerModel = ManagerModel.new(client)
	var manager: ManagerScreen = root.get_node("%Manager") as ManagerScreen
	manager.bind(model)
	model.loaded = true
	model.first_run = true
	manager.render()
	root.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	root.size = Vector2(MainWindowGeometry.MIN_SIZE)
	var header: HeaderController = HeaderController.new()
	_host.add_child(header)
	header.setup(_updates("hdr-narrow"), root)
	header.show_hello({"game_release": "0.3.8"})
	var margin: Container = root.get_node("Margin") as Container
	var column: Container = root.get_node("Margin/Column") as Container
	var row: Container = root.get_node("Margin/Column/Header") as Container
	for container: Container in [margin, column, row]:
		container.notification(Container.NOTIFICATION_SORT_CHILDREN)
	var buttons: Array[Button] = [root.find_child("ReportBug", true, false) as Button, root.find_child("ShareIdea", true, false) as Button, root.find_child("Discord", true, false) as Button, root.find_child("PreferencesButton", true, false) as Button, root.get_node("%AboutButton") as Button]
	var last_right: float = -1.0
	for button: Button in buttons:
		check(button.size.x >= button.get_combined_minimum_size().x, "%s keeps its whole label" % button.name)
		check(button.position.x >= last_right, "%s does not overlap" % button.name)
		check(button.global_position.x + button.size.x <= root.global_position.x + root.size.x + 0.5, "%s stays inside window: right=%s root=%s row=%s margin=%s" % [button.name, button.global_position.x + button.size.x, root.size, row.size, margin.size])
		last_right = button.position.x + button.size.x
	_host.free()
	client.shutdown()

extends TestCase
## About names FFmpeg, its licence and its source, only for a game that holds licenses/ffmpeg.


## A game folder that holds licenses/ffmpeg.
func _game_with_decoder(name: String) -> String:
	var folder: String = UpdateFixture.temp_dir(name)
	DirAccess.make_dir_recursive_absolute(folder.path_join("licenses/ffmpeg"))
	return folder


## The header nodes HeaderController looks up by unique name, as the main scene lays them out.
func _header_root() -> Control:
	var root: Control = Control.new()
	var margin: MarginContainer = MarginContainer.new()
	margin.name = "Margin"
	root.add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.name = "Column"
	margin.add_child(column)
	var row: HBoxContainer = HBoxContainer.new()
	column.add_child(row)
	var titles: VBoxContainer = VBoxContainer.new()
	row.add_child(titles)
	var problem: VBoxContainer = VBoxContainer.new()
	column.add_child(problem)
	var parts: Dictionary = {"TitleLabel": [titles, Label.new()], "SubtitleLabel": [titles, Label.new()],
		"AboutButton": [row, Button.new()], "Problem": [null, problem], "StatusLabel": [problem, Label.new()]}
	for name: String in parts:
		var holder: Node = parts[name][0]
		var node: Node = parts[name][1]
		node.name = name
		if holder != null:
			holder.add_child(node)
		node.owner = root
		node.unique_name_in_owner = true
	return root


func test_both_links_are_inside_the_dialog_the_header_opens() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var host: Node = Node.new()
	tree.root.get_child(0).add_child(host)
	var root: Control = _header_root()
	host.add_child(root)
	var header: HeaderController = HeaderController.new()
	host.add_child(header)
	var work: String = UpdateFixture.temp_dir("about-fits")
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work.path_join("updates")), download)
	client.add_child(download)
	header.setup(UpdatesPanel.new(client), root)
	var about: AboutPanel = header.about_panel()
	about.game_folder = _game_with_decoder("about-fits-game")
	header.open_about()
	for frame: int in 5:
		await tree.process_frame
	var views: Array[Node] = about.find_children("*", "ScrollContainer", true, false)
	check_equal(views.size(), 1, "one scrolling area")
	var view: ScrollContainer = views[0] as ScrollContainer
	check(not view.get_v_scroll_bar().visible, "nothing to scroll, dialog %s" % about.size)
	for link_name: String in ["FfmpegLicence", "FfmpegSource"]:
		var link: LinkButton = about.find_child(link_name, true, false) as LinkButton
		check(link != null and link.is_visible_in_tree() and view.get_global_rect().encloses(link.get_global_rect()),
			"%s is inside the visible dialog: link %s, view %s" % [link_name, link.get_global_rect(), view.get_global_rect()])
	host.free()


func _panel(folder: String) -> AboutPanel:
	var about: AboutPanel = AboutPanel.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(about)
	about.bind()
	about.game_folder = folder
	about.show_info({}, "", "")
	return about


func test_a_game_without_the_decoder_shows_no_ffmpeg_credit() -> void:
	var about: AboutPanel = _panel(UpdateFixture.temp_dir("about-no-decoder"))
	var credit: Control = about.find_child("DecoderCredit", true, false) as Control
	check(credit != null and not credit.visible, "no FFmpeg credit without licenses/ffmpeg")
	check_equal(about.dialog_size(), AboutPanel.SIZE, "the dialog keeps its usual size")
	about.free()


func test_a_game_with_the_decoder_shows_the_credit_and_opens_both_links() -> void:
	var about: AboutPanel = _panel(_game_with_decoder("about-decoder"))
	var opened: Array[String] = []
	about.shell_open = func(url: String) -> Error:
		opened.append(url)
		return OK
	var credit: Control = about.find_child("DecoderCredit", true, false) as Control
	check(credit != null and credit.visible, "the credit is shown")
	var line: Label = about.find_child("DecoderText", true, false) as Label
	check_contains(line.text, "This software uses libraries from the FFmpeg project under the LGPLv2.1", "FFmpeg's line")
	var licence: LinkButton = about.find_child("FfmpegLicence", true, false) as LinkButton
	var source: LinkButton = about.find_child("FfmpegSource", true, false) as LinkButton
	check(licence != null and source != null, "a licence button and a source button")
	if licence != null and source != null:
		licence.pressed.emit()
		source.pressed.emit()
		check_equal(opened, [EawrLinks.FFMPEG_LICENCE_URL, EawrLinks.FFMPEG_SOURCE_URL] as Array[String], "each opens its page")
	about.free()

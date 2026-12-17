extends TestCase
## About names FFmpeg, its licence and its source, only for a game that holds licenses/ffmpeg.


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
	about.free()


func test_a_game_with_the_decoder_shows_the_credit_and_opens_both_links() -> void:
	var folder: String = UpdateFixture.temp_dir("about-decoder")
	DirAccess.make_dir_recursive_absolute(folder.path_join("licenses/ffmpeg"))
	var about: AboutPanel = _panel(folder)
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

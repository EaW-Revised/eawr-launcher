extends TestCase
## launcher#234: the Preferences button that opens the game's data folder (logs and saves).


func test_path_is_the_games_user_dir_on_both_platforms() -> void:
	check_equal(GameDataFolder.resolve({}, "<appdata>", "Windows"), "<appdata>/Godot/app_userdata/EAWR Viewer", "Windows: Godot/app_userdata/EAWR Viewer under APPDATA")
	check_equal(GameDataFolder.resolve({}, "<home>/.local/share", "Linux"), "<home>/.local/share/godot/app_userdata/EAWR Viewer", "Linux: ~/.local/share/godot/app_userdata/EAWR Viewer")
	check_equal(GameDataFolder.resolve({}), GameWindowPlace.game_folder(), "the same rule as the window-place reader on this machine")


func test_a_redirected_data_folder_wins() -> void:
	check_equal(GameDataFolder.resolve({"--user-data": "<fixture>/custom"}, "<appdata>", "Windows"), "<fixture>/custom", "--user-data")


func _folder(path: String, exists: bool, results: Array, error: int = OK) -> GameDataFolder:
	var data: GameDataFolder = GameDataFolder.new(path)
	data.opener.folder_exists = func(_p: String) -> bool: return exists
	data.opener.shell_open = func(p: String) -> int:
		results.append(p)
		return error
	return data


func test_open_hands_the_folder_to_the_file_manager() -> void:
	var opened: Array = []
	var data: GameDataFolder = _folder("<fixture>/EAWR Viewer", true, opened)
	check_equal(data.open(), "", "no problem")
	check_equal(opened, ["<fixture>/EAWR Viewer/"], "opened as a folder")


func test_missing_folder_is_said_in_plain_words_and_nothing_opens() -> void:
	var opened: Array = []
	var data: GameDataFolder = _folder("<fixture>/EAWR Viewer", false, opened)
	check_equal(data.open(), GameDataFolder.MISSING_NOTE, "plain note")
	check_equal(opened.size(), 0, "no file manager call")


func test_an_open_that_fails_names_the_folder() -> void:
	var opened: Array = []
	var data: GameDataFolder = _folder("<fixture>/EAWR Viewer", true, opened, ERR_CANT_OPEN)
	check_equal(data.open(), GameDataFolder.FAILED_NOTE % "<fixture>/EAWR Viewer", "failure text")


func test_preferences_button_opens_and_shows_the_note() -> void:
	var work: String = UpdateFixture.temp_dir("preferences-data-folder")
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work.path_join("updates")), download)
	client.add_child(download)
	var updates: UpdatesPanel = UpdatesPanel.new(client)
	updates.startup_checks_allowed = false
	var panel: PreferencesPanel = PreferencesPanel.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(panel)
	panel.bind(updates, LayerNames.new(work.path_join("names.json")))
	var opened: Array = []
	panel.data_folder = _folder("<fixture>/EAWR Viewer", false, opened)
	var button: Button = panel.find_child("OpenGameDataFolder", true, false) as Button
	var note: Label = panel.find_child("GameDataNote", true, false) as Label
	check(button != null and not note.visible, "button, no note yet")
	button.pressed.emit()
	check(note.visible and note.text == GameDataFolder.MISSING_NOTE, "missing folder note")
	panel.data_folder = _folder("<fixture>/EAWR Viewer", true, opened)
	button.pressed.emit()
	check(not note.visible, "note gone after a good open")
	check_equal(opened, ["<fixture>/EAWR Viewer/"], "one open")
	panel.free()

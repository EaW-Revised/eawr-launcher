extends TestCase
## game#10301: the Preferences button left of About, "Edit files with", and what moved out of About.


func _bound(name: String) -> Dictionary:
	var work: String = UpdateFixture.temp_dir(name)
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work.path_join("updates")), download)
	client.add_child(download)
	var updates: UpdatesPanel = UpdatesPanel.new(client)
	updates.startup_checks_allowed = false
	var settings: LayerNames = LayerNames.new(work.path_join("names.json"))
	var panel: PreferencesPanel = PreferencesPanel.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(panel)
	panel.bind(updates, settings)
	return {"panel": panel, "settings": settings, "updates": updates}


func test_edit_files_with_is_remembered_and_can_go_back_to_the_default() -> void:
	var parts: Dictionary = _bound("preferences-program")
	var panel: PreferencesPanel = parts["panel"]
	var settings: LayerNames = parts["settings"]
	var own: CheckBox = panel.find_child("OwnProgram", true, false) as CheckBox
	var system: CheckBox = panel.find_child("SystemDefault", true, false) as CheckBox
	var shown: Label = panel.find_child("ProgramName", true, false) as Label
	check(system.button_pressed, "default at first")
	check_equal(shown.text, "none chosen", "none yet")
	panel.choose_program("<fixture>/tools/editor.exe")
	check(own.button_pressed, "own program")
	check_equal(shown.text, "editor.exe", "its name")
	check_equal(ExternalOpen.program(settings), "<fixture>/tools/editor.exe", "saved")
	system.pressed.emit()
	check_equal(ExternalOpen.program(settings), "", "back to the system's text editor")
	panel.free()


func test_updates_and_leftover_folders_are_in_preferences_not_in_about() -> void:
	var parts: Dictionary = _bound("preferences-moved")
	var panel: PreferencesPanel = parts["panel"]
	var updates: UpdatesPanel = parts["updates"]
	check(panel.is_ancestor_of(updates), "the update settings")
	check(panel.find_child("RemoveLeftoverFolders", true, false) != null, "the cleanup button")
	var about: AboutPanel = AboutPanel.new()
	about.bind()
	check(about.find_child("RemoveLeftoverFolders", true, false) == null, "not in About")
	check(about.value_label("Launcher") != null, "About keeps the versions")
	about.free()
	panel.free()

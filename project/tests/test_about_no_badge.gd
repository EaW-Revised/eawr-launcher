extends TestCase
## The About button never carries an update badge: the update strip is the only update signal in the header.


func _about_node_state() -> Dictionary:
	var scene: PackedScene = load("res://main.tscn") as PackedScene
	var state: SceneState = scene.get_state()
	for index: int in state.get_node_count():
		if state.get_node_name(index) == "AboutButton":
			var found: Dictionary = {"type": state.get_node_type(index), "properties": {}}
			for property: int in state.get_node_property_count(index):
				found["properties"][state.get_node_property_name(index, property)] = state.get_node_property_value(index, property)
			return found
	return {}


func test_about_button_is_a_plain_button_with_no_drawing_script() -> void:
	var about: Dictionary = _about_node_state()
	check(not about.is_empty(), "the main scene has an About button")
	check_equal(about.get("type"), &"Button", "About is a plain Button")
	var properties: Dictionary = about.get("properties", {})
	check(not properties.has("script"), "no script on About, so nothing draws a badge over it")
	check_equal(properties.get("text"), "About", "label kept")


func test_no_badge_class_or_colour_is_left() -> void:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		var class_name_found: StringName = entry.get("class", &"")
		check(class_name_found != &"AboutButton", "the AboutButton badge class is gone")
	var style: Script = load("res://src/ui/strip_style.gd") as Script
	var constants: Dictionary = style.get_script_constant_map()
	check(not constants.has("BADGE"), "no badge colour in StripStyle")


func test_the_header_controller_sets_no_badge() -> void:
	var header_source: String = FileAccess.get_file_as_string("res://src/ui/header_controller.gd")
	check(not header_source.contains("badge"), "the header controller sets no badge")


## What the About button draws, in the things a badge would change: a child node, an icon, a script, a draw
## callback, or a style or colour override.
func _button_look(button: Button) -> Dictionary:
	var overrides: Array[String] = []
	for name: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		if button.has_theme_stylebox_override(name):
			overrides.append("stylebox:" + name)
	for name: String in ["font_color", "font_hover_color", "font_pressed_color", "icon_normal_color"]:
		if button.has_theme_color_override(name):
			overrides.append("color:" + name)
	return {"children": button.get_child_count(true), "icon": button.icon, "script": button.get_script(),
		"draw_calls": button.get_signal_connection_list("draw").size(), "overrides": overrides, "text": button.text}


## The main window's header nodes, by the same names and paths, with the About button set up exactly as the main
## scene sets it. (The whole main scene is not used: it starts the service and builds the manager.)
func _header_root() -> Control:
	var root: Control = Control.new()
	var margin: MarginContainer = MarginContainer.new()
	margin.name = "Margin"
	root.add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.name = "Column"
	margin.add_child(column)
	var header_row: HBoxContainer = HBoxContainer.new()
	column.add_child(header_row)
	var titles: VBoxContainer = VBoxContainer.new()
	header_row.add_child(titles)
	var about: Button = Button.new()
	var scene_properties: Dictionary = _about_node_state().get("properties", {})
	for property: StringName in scene_properties:
		about.set(property, scene_properties[property])
	var problem: VBoxContainer = VBoxContainer.new()
	column.add_child(HSeparator.new())
	column.add_child(problem)
	var parts: Dictionary = {"TitleLabel": [titles, Label.new()], "SubtitleLabel": [titles, Label.new()],
		"AboutButton": [header_row, about], "Problem": [null, problem], "StatusLabel": [problem, Label.new()]}
	for name: String in parts:
		var holder: Node = parts[name][0]
		var node: Node = parts[name][1]
		node.name = name
		if holder != null:
			holder.add_child(node)
		node.owner = root
		node.unique_name_in_owner = true
	return root


func test_with_an_update_offered_about_has_no_badge_node_or_drawing() -> void:
	var work: String = UpdateFixture.temp_dir("about-offered")
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work.path_join("updates")), download)
	client.add_child(download)
	client.installed_version = "0.3.8"
	client.settings.set_enabled(true)
	var updates: UpdatesPanel = UpdatesPanel.new(client)
	var host: Node = Node.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(host)
	var main: Control = _header_root()
	host.add_child(main)
	var header: HeaderController = HeaderController.new()
	host.add_child(header)
	header.setup(updates, main)
	var button: Button = main.get_node("%AboutButton") as Button
	var before: Dictionary = _button_look(button)
	check_equal(UpdateStripSnapshot.strip(updates).get("kind"), UpdateStripModel.KIND_NONE, "no update known yet")
	client.manifest = {"version": "0.3.11"}
	updates._refresh()
	header.refresh()
	var offered: Dictionary = UpdateStripSnapshot.strip(updates)
	check_equal(offered.get("kind"), UpdateStripModel.KIND_AVAILABLE, "an update is offered now")
	check_contains(str(offered.get("text")), "0.3.11", "the strip names the offered update")
	var after: Dictionary = _button_look(button)
	check_equal(after, before, "offering an update changes nothing on the About button")
	check_equal(after.get("children"), 0, "no badge node under About")
	check(after.get("icon") == null, "no badge icon on About")
	check(after.get("script") == null, "no script draws on About")
	check_equal(after.get("draw_calls"), 0, "nothing draws over About")
	check_equal(after.get("overrides"), [], "no badge colour or style on About")
	check_equal(after.get("text"), "About", "the label stays About")
	host.free()


func test_remove_leftover_game_folders_lives_in_preferences() -> void:
	var work: String = UpdateFixture.temp_dir("about-cleanup")
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work.path_join("updates")), download)
	client.add_child(download)
	var updates: UpdatesPanel = UpdatesPanel.new(client)
	var about: PreferencesPanel = PreferencesPanel.new()
	var host: Node = Node.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(host)
	host.add_child(about)
	about.bind(updates, LayerNames.new(work.path_join("names.json")))
	var button: Button = about.find_child("RemoveLeftoverFolders", true, false) as Button
	check(button != null, "Preferences has the Remove leftover game folders button")
	if button != null:
		check_equal(button.text, "Remove leftover game folders", "label")
		var asked: Array[int] = [0]
		about.cleanup_requested.connect(func() -> void: asked[0] += 1)
		button.pressed.emit()
		check_equal(asked[0], 1, "pressing it asks the main window to clean (which confirms first)")
		var holder: Node = button.get_parent()
		while holder != null and not holder is ScrollContainer:
			holder = holder.get_parent()
		var scroll: ScrollContainer = holder as ScrollContainer
		check(scroll != null, "the button is inside the scrolling area, so a player can scroll down to it")
		if scroll != null:
			check(scroll.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED, "Preferences scrolls vertically, with its scrollbar shown when it overflows")
	var note: Label = about.find_child("RemoveLeftoverNote", true, false) as Label
	check(note != null and note.text.begins_with("Deletes the folders of stopped extra game copies"), "one plain line under it")
	host.free()

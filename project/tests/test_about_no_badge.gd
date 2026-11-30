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
	var properties: Dictionary = about.get("properties", {}) as Dictionary
	check(not properties.has("script"), "no script on About, so nothing draws a badge over it")
	check_equal(properties.get("text"), "About", "label kept")


func test_no_badge_class_or_colour_is_left() -> void:
	for entry: Dictionary in ProjectSettings.get_global_class_list():
		check(entry.get("class") != &"AboutButton", "the AboutButton badge class is gone")
	var style: Script = load("res://src/ui/strip_style.gd") as Script
	var constants: Dictionary = style.get_script_constant_map()
	check(not constants.has("BADGE"), "no badge colour in StripStyle")


func test_the_header_controller_sets_no_badge() -> void:
	var header_source: String = FileAccess.get_file_as_string("res://src/ui/header_controller.gd")
	check(not header_source.contains("badge"), "the header controller sets no badge")

extends TestCase
## The launcher and Revised are siblings in the player folder.

const Main = preload("res://src/main.gd")


func test_icon_path_present_and_missing() -> void:
	var root: String = ProjectSettings.globalize_path("user://window-icon-test")
	var launcher: String = root.path_join("launcher")
	var revised: String = root.path_join("Revised")
	var icon: String = revised.path_join("revised.ico")
	DirAccess.make_dir_recursive_absolute(revised)
	DirAccess.remove_absolute(icon)
	check_equal(Main._window_icon_path(launcher + "/"), "", "missing icon keeps the existing icon")
	var file: FileAccess = FileAccess.open(icon, FileAccess.WRITE)
	file.store_string("fixture")
	file.close()
	check_equal(Main._window_icon_path(launcher + "/"), icon, "icon resolves beside the launcher")
	DirAccess.remove_absolute(icon)
	DirAccess.remove_absolute(revised)
	DirAccess.remove_absolute(root)

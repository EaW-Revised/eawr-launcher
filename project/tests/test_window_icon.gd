extends TestCase
## The launcher and Revised are siblings in the player folder.

func test_icon_path_present_and_missing() -> void:
	var root: String = ProjectSettings.globalize_path("user://window-icon-test")
	var launcher: String = root.path_join("launcher")
	var revised: String = root.path_join("Revised")
	var icon: String = revised.path_join("revised.ico")
	DirAccess.make_dir_recursive_absolute(revised)
	DirAccess.remove_absolute(icon)
	check_equal(WindowIcon.path_for(launcher + "/"), "", "missing icon keeps the existing icon")
	var file: FileAccess = FileAccess.open(icon, FileAccess.WRITE)
	file.store_string("fixture")
	file.close()
	check_equal(WindowIcon.path_for(launcher + "/"), icon, "icon resolves beside the launcher")
	DirAccess.remove_absolute(icon)
	DirAccess.remove_absolute(revised)
	DirAccess.remove_absolute(root)


func test_linux_icon_image_is_available() -> void:
	var texture: Texture2D = load("res://revised-logo.png") as Texture2D
	var image: Image = texture.get_image() if texture != null else null
	check(image != null and not image.is_empty(), "the Linux icon source is a readable image")

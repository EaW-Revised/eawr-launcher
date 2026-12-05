class_name WindowIcon
extends RefCounted
## Uses the Revised icon shared with the player installation.


static func path_for(project_dir: String) -> String:
	var path: String = project_dir.trim_suffix("/").get_base_dir().path_join("Revised/revised.ico")
	return path if FileAccess.file_exists(path) else ""


static func install() -> void:
	if OS.get_name() == "Linux":
		var texture: Texture2D = load("res://revised-logo.png") as Texture2D
		var image: Image = texture.get_image() if texture != null else null
		if image != null and not image.is_empty():
			DisplayServer.set_icon(image)
		return
	var path: String = path_for(ProjectSettings.globalize_path("res://"))
	if path.is_empty():
		print("Launcher icon not found; keeping the current icon.")
		return
	DisplayServer.set_native_icon(path)

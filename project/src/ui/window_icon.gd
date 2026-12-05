class_name WindowIcon
extends RefCounted
## Uses the Revised icon shared with the player installation.


static func path_for(project_dir: String) -> String:
	var path: String = project_dir.trim_suffix("/").get_base_dir().path_join("Revised/revised.ico")
	return path if FileAccess.file_exists(path) else ""


static func load_image(path: String) -> Image:
	var image: Image = Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		return null
	return image


static func install() -> void:
	if OS.get_name() == "Linux":
		var image: Image = load_image("res://revised-logo.png")
		if image != null and not image.is_empty():
			DisplayServer.set_icon(image)
		return
	var path: String = path_for(ProjectSettings.globalize_path("res://"))
	if path.is_empty():
		print("Launcher icon not found; keeping the current icon.")
		return
	DisplayServer.set_native_icon(path)

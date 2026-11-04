class_name ManagerPresence
extends RefCounted
## Each window owns one randomly named heartbeat. Other windows only read it.
var directory: String
var path: String

func _init(root: String) -> void:
	directory = root.path_join("managers")
	DirAccess.make_dir_recursive_absolute(directory)
	path = directory.path_join(Crypto.new().generate_random_bytes(16).hex_encode() + ".claim")

func beat() -> bool:
	var temporary: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"pid": OS.get_process_id()}))
	file.close()
	return DirAccess.rename_absolute(temporary, path) == OK

func other_live() -> bool:
	var now: int = int(Time.get_unix_time_from_system())
	for name: String in DirAccess.get_files_at(directory):
		var candidate: String = directory.path_join(name)
		if candidate != path and name.ends_with(".claim") and now - int(FileAccess.get_modified_time(candidate)) <= 10:
			return true
	return false

func release() -> void:
	DirAccess.remove_absolute(path)

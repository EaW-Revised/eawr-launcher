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

func other_live(now: int = -1) -> bool:
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	var live: bool = false
	if not DirAccess.dir_exists_absolute(directory):
		return false
	for name: String in DirAccess.get_files_at(directory):
		var candidate: String = directory.path_join(name)
		if candidate == path or not _is_claim_name(name):
			continue
		var modified: int = int(FileAccess.get_modified_time(candidate))
		var age: int = now - modified
		if age > 3600 and modified == int(FileAccess.get_modified_time(candidate)):
			DirAccess.remove_absolute(candidate)
		elif age <= 10:
			live = true
	return live

static func _is_claim_name(name: String) -> bool:
	if not name.ends_with(".claim"):
		return false
	var id: String = name.trim_suffix(".claim")
	if id.length() != 32:
		return false
	for character: String in id:
		if not character in "0123456789abcdef":
			return false
	return true

func release() -> void:
	DirAccess.remove_absolute(path)

class_name InstanceCleanup
extends RefCounted
## Only instance folders without any claim or launcher state are eligible.
static func clean(root: String) -> int:
	var removed: int = 0
	var parent: String = root.path_join("instances")
	var base: DirAccess = DirAccess.open(parent)
	if base == null:
		return 0
	for id: int in range(2, 9):
		var name: String = str(id)
		var folder: String = parent.path_join(name)
		if not base.dir_exists(name) or base.is_link(name):
			continue
		var state_dir: String = folder.path_join("launcher")
		if FileAccess.file_exists(folder.path_join(".claim")):
			continue
		var has_state: bool = false
		if DirAccess.dir_exists_absolute(state_dir):
			for file: String in DirAccess.get_files_at(state_dir):
				has_state = has_state or file.to_lower().ends_with(".json")
		if has_state:
			continue
		if _remove_tree(folder):
			removed += 1
	return removed

static func _remove_tree(path: String) -> bool:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		return false
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while not name.is_empty():
		if dir.is_link(name):
			dir.list_dir_end()
			return false
		var child: String = path.path_join(name)
		if dir.current_is_dir():
			if not _remove_tree(child):
				dir.list_dir_end()
				return false
		elif DirAccess.remove_absolute(child) != OK:
			dir.list_dir_end()
			return false
		name = dir.get_next()
	dir.list_dir_end()
	return DirAccess.remove_absolute(path) == OK

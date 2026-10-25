extends SceneTree
## Compiles every script of the project with its warnings-as-errors settings (tools/lint.py runs it).
## Prints "CHECK-FAIL <path>" per script that does not compile and quits with 1 when there is any.


func _initialize() -> void:
	var failed: int = 0
	var scripts: PackedStringArray = _scripts_under("res://")
	for path: String in scripts:
		var script: Script = ResourceLoader.load(path, "Script", ResourceLoader.CACHE_MODE_IGNORE)
		if script == null or not script.can_instantiate():
			print("CHECK-FAIL %s" % path)
			failed += 1
	print("checked %d scripts, %d failed" % [scripts.size(), failed])
	quit(1 if failed > 0 else 0)


static func _scripts_under(folder: String) -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	for name: String in DirAccess.get_directories_at(folder):
		if not name.begins_with("."):
			found.append_array(_scripts_under(folder.path_join(name)))
	for name: String in DirAccess.get_files_at(folder):
		if name.ends_with(".gd"):
			found.append(folder.path_join(name))
	found.sort()
	return found

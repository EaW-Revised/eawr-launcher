class_name ZipModImport
extends RefCounted
## Unpacks a checked zip (see ZipModCheck) into the game's own Mods folder: first into a hidden staging folder inside it,
## then renamed into place, so a failed unpack never leaves a half-written mod. There is no undo: a replaced copy is
## deleted once the new one is in place.

const STAGING: String = ".eawr-adding-"
const OLD_COPY: String = ".eawr-old-"
const KEEP_BOTH: String = "keep_both"
const REPLACE: String = "replace"


## `<game root>/corruption/Mods`, the Forces of Corruption Mods folder (never the Steam workshop folder).
static func mods_dir(game_root: String) -> String:
	return game_root.path_join("corruption").path_join("Mods")


## The existing folder in `dir` that `name` would collide with (compared without case, as Windows does), or "".
static func clash(dir: String, name: String) -> String:
	if not DirAccess.dir_exists_absolute(dir):
		return ""
	for existing: String in DirAccess.get_directories_at(dir):
		if existing.to_lower() == name.to_lower():
			return existing
	return ""


## "<name> 2", "<name> 3", ... : the first folder name not in use.
static func free_name(dir: String, name: String) -> String:
	var number: int = 2
	while not clash(dir, "%s %d" % [name, number]).is_empty() or FileAccess.file_exists(dir.path_join("%s %d" % [name, number])):
		number += 1
	return "%s %d" % [name, number]


## {"ok": bool, "error": String, "path": String, "name": String}. `mode` is "" (no clash expected), KEEP_BOTH or REPLACE;
## a clash with mode "" is refused and nothing is written.
static func install(plan: Dictionary, zip_path: String, dir: String, mode: String) -> Dictionary:
	var wanted: String = str(plan.get("name", ""))
	if wanted.is_empty() or not UpdateData.flag(plan.get("ok")):
		return _fail("There is nothing to add.")
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return _fail("The game's Mods folder cannot be created: %s" % dir)
	_remove_leftovers(dir)
	var existing: String = clash(dir, wanted)
	var final_name: String = wanted
	if not existing.is_empty():
		if mode == KEEP_BOTH:
			final_name = free_name(dir, wanted)
		elif mode != REPLACE:
			return _fail("A mod named %s is already in the Mods folder. Nothing was added." % existing)
	elif FileAccess.file_exists(dir.path_join(wanted)):
		return _fail("A file named %s is in the Mods folder. Nothing was added." % wanted)
	var stage: String = dir.path_join("%s%d" % [STAGING, Time.get_ticks_usec()])
	var written: String = _extract(plan, zip_path, stage)
	if not written.is_empty():
		UpdateStore.remove_tree(stage)
		return _fail(written)
	var final_path: String = dir.path_join(final_name)
	var swapped: String = _swap_in(dir, stage, final_path, existing if mode == REPLACE else "")
	if not swapped.is_empty():
		UpdateStore.remove_tree(stage)
		return _fail(swapped)
	return {"ok": true, "error": "", "path": final_path, "name": final_name}


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message, "path": "", "name": ""}


## Empty string on success, else the reason. Every file must unpack to exactly the size the zip's directory declared.
static func _extract(plan: Dictionary, zip_path: String, stage: String) -> String:
	var reader: ZIPReader = ZIPReader.new()
	if reader.open(zip_path) != OK:
		return "The zip cannot be opened."
	if DirAccess.make_dir_recursive_absolute(stage) != OK:
		reader.close()
		return "A folder cannot be created in the game's Mods folder."
	var rows: Array = plan["entries"]
	for item: Variant in rows:
		var entry: Dictionary = item
		var target: String = stage.path_join(str(entry["rel"]))
		if UpdateData.flag(entry["dir"]):
			if DirAccess.make_dir_recursive_absolute(target) != OK:
				reader.close()
				return "A folder cannot be created: %s" % str(entry["rel"]).left(60)
			continue
		var bytes: PackedByteArray = reader.read_file(str(entry["zip"]))
		if bytes.size() != UpdateData.integer(entry["size"]):
			reader.close()
			return "A file in the zip is damaged: %s" % str(entry["rel"]).left(60)
		if DirAccess.make_dir_recursive_absolute(target.get_base_dir()) != OK:
			reader.close()
			return "A folder cannot be created: %s" % str(entry["rel"]).left(60)
		var out: FileAccess = FileAccess.open(target, FileAccess.WRITE)
		if out == null:
			reader.close()
			return "A file cannot be written: %s" % str(entry["rel"]).left(60)
		out.store_buffer(bytes)
		out.close()
	reader.close()
	return ""


## Moves the staged folder to `final_path`. With `replaced` set, the old folder is renamed aside first and deleted after.
static func _swap_in(dir: String, stage: String, final_path: String, replaced: String) -> String:
	var aside: String = ""
	if not replaced.is_empty():
		aside = dir.path_join("%s%d" % [OLD_COPY, Time.get_ticks_usec()])
		if DirAccess.rename_absolute(dir.path_join(replaced), aside) != OK:
			return "The old copy could not be replaced (is the game or another program using it?). Nothing was changed."
	if DirAccess.rename_absolute(stage, final_path) != OK:
		if not aside.is_empty():
			DirAccess.rename_absolute(aside, dir.path_join(replaced))
		return "The mod could not be moved into the Mods folder."
	if not aside.is_empty():
		UpdateStore.remove_tree(aside)
	return ""


## Staging and old-copy folders left by an interrupted earlier import. Only folders with our own prefixes are touched.
static func _remove_leftovers(dir: String) -> void:
	for existing: String in DirAccess.get_directories_at(dir):
		if existing.begins_with(STAGING) or existing.begins_with(OLD_COPY):
			UpdateStore.remove_tree(dir.path_join(existing))

class_name ZipModImport
extends RefCounted
## Unpacks a checked zip (see ZipModCheck) into the game's own Mods folder: first into a hidden staging folder inside it,
## then renamed into place, so a failed or cancelled unpack never leaves a half-written mod. There is no undo: a replaced
## copy is deleted once the new one is in place, and not a moment earlier.

const STAGING: String = ".eawr-adding-"
const OLD_COPY: String = ".eawr-old-"
const KEEP_BOTH: String = "keep_both"
const REPLACE: String = "replace"
const CANCELLED: String = "cancelled"
const CHUNK: int = 8388608
const SPACE_MARGIN: int = 268435456
const MAX_PATH: int = 259
const STAGING_ALLOWANCE: int = 40

## Test seams (unset in the product): a replacement for the free-space probe (Callable(dir) -> bytes), and a forced
## failure of the final move into place, and the age after which a staging folder counts as abandoned.
static var space_probe: Callable = Callable()
static var fail_move: bool = false
static var stale_seconds: float = 86400.0


## `<game root>/corruption/Mods`, the Forces of Corruption Mods folder (never the Steam workshop folder) of a service that does not name it.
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


## Thread entry: installs, then publishes the result on the job (the screen polls `job.is_finished()`).
static func run(plan: Dictionary, zip_path: String, dir: String, mode: String, job: ZipImportJob) -> void:
	job.finish(install(plan, zip_path, dir, mode, job))


## {"ok": bool, "error": String, "path": String, "name": String, "cancelled": bool}. `mode` is "" (no clash expected),
## KEEP_BOTH or REPLACE; a clash with mode "" is refused and nothing is written. Safe to call from a worker thread.
## THE USER'S MOD IS NEVER LOST (rule, tested by test_replace_*): the existing folder is only touched after the new copy
## is completely unpacked, it is renamed aside (never deleted) while the new one is moved in, and it is deleted only once
## the new one is in place. Every failure and every cancel leaves it untouched or puts it back.
static func install(plan: Dictionary, zip_path: String, dir: String, mode: String, job: ZipImportJob = null) -> Dictionary:
	var progress: ZipImportJob = job if job != null else ZipImportJob.new()
	var wanted: String = str(plan.get("name", ""))
	if wanted.is_empty() or not UpdateData.flag(plan.get("ok")):
		return _fail("There is nothing to add.")
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return _fail("The game's Mods folder cannot be created: %s" % dir)
	var too_long: String = _path_too_long(plan, dir)
	if not too_long.is_empty():
		return _fail(too_long)
	var needed: String = _space_error(dir, UpdateData.integer(plan.get("total", 0)))
	if not needed.is_empty():
		return _fail(needed)
	_recover_leftovers(dir)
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
	progress.set_total(UpdateData.integer(plan.get("total", 0)))
	var written: String = _extract(plan, zip_path, stage, progress)
	if not written.is_empty():
		UpdateStore.remove_tree(stage)
		return _fail(written, written == CANCELLED)
	var swapped: String = ""
	for _attempt: int in 4:
		swapped = _swap_in(dir, stage, dir.path_join(final_name), existing if mode == REPLACE else "")
		# Keep both: another program may have taken the free name between the check and the rename; take the next one.
		if swapped.is_empty() or mode != KEEP_BOTH or clash(dir, final_name).is_empty():
			break
		final_name = free_name(dir, wanted)
	if not swapped.is_empty():
		UpdateStore.remove_tree(stage)
		return _fail(swapped)
	return {"ok": true, "error": "", "path": dir.path_join(final_name), "name": final_name, "cancelled": false}


static func _fail(message: String, cancelled: bool = false) -> Dictionary:
	return {"ok": false, "error": "Cancelled. Nothing was added." if cancelled else message, "path": "", "name": "", "cancelled": cancelled}


## "" or the reason when the longest staged path would pass the Windows path limit.
static func _path_too_long(plan: Dictionary, dir: String) -> String:
	var longest: int = 0
	for item: Variant in plan.get("entries", []):
		var entry: Dictionary = item
		longest = maxi(longest, str(entry["rel"]).length())
	if dir.length() + STAGING_ALLOWANCE + longest > MAX_PATH:
		return "The Mods folder's path is too long for this mod's longest file. Nothing was added."
	return ""


## "" or the reason when the target volume cannot hold the unpacked mod plus a margin.
static func _space_error(dir: String, total: int) -> String:
	var free: int = UpdateData.integer(space_probe.call(dir)) if space_probe.is_valid() else _space_left(dir)
	if free >= 0 and free < total + SPACE_MARGIN:
		return "There is not enough free disk space for this mod (needs %d MB, %d MB free). Nothing was added." % [
			(total + SPACE_MARGIN) / 1048576, free / 1048576]
	return ""


## Free bytes on the volume of `dir`, or -1 when unknown.
static func _space_left(dir: String) -> int:
	var access: DirAccess = DirAccess.open(dir)
	if access == null:
		return -1
	var free: int = access.get_space_left()
	return free if free > 0 else -1


## Empty string on success, CANCELLED, or the reason. Every file must unpack to exactly the size the zip's directory
## declared, and the bytes actually written are counted against the declared total and the 8 GB cap.
static func _extract(plan: Dictionary, zip_path: String, stage: String, job: ZipImportJob) -> String:
	var reader: ZIPReader = ZIPReader.new()
	if reader.open(zip_path) != OK:
		return "The zip cannot be opened."
	if DirAccess.make_dir_recursive_absolute(stage) != OK:
		reader.close()
		return "A folder cannot be created in the game's Mods folder."
	var declared_total: int = UpdateData.integer(plan.get("total", 0))
	var written_total: int = 0
	var rows: Array = plan["entries"]
	for item: Variant in rows:
		if job.is_cancelled():
			reader.close()
			return CANCELLED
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
		var at: int = 0
		while at < bytes.size():
			var slice: PackedByteArray = bytes.slice(at, at + CHUNK)
			written_total += slice.size()
			if written_total > declared_total or written_total > ZipModCheck.MAX_TOTAL_BYTES:
				out.close()
				reader.close()
				return "The zip unpacks to more than it declared. Nothing was added."
			out.store_buffer(slice)
			at += slice.size()
			job.add_done(slice.size())
			if job.is_cancelled():
				out.close()
				reader.close()
				return CANCELLED
		out.close()
	reader.close()
	if job.is_cancelled():
		return CANCELLED
	return ""


## Moves the staged folder to `final_path`. With `replaced` set, the old folder is renamed aside first (named after the
## folder it came from, so an interrupted run can put it back) and deleted only after the new one is in place.
static func _swap_in(dir: String, stage: String, final_path: String, replaced: String) -> String:
	var aside: String = ""
	if not replaced.is_empty():
		aside = dir.path_join("%s%d-%s" % [OLD_COPY, Time.get_ticks_usec(), replaced])
		if DirAccess.rename_absolute(dir.path_join(replaced), aside) != OK:
			return "The old copy could not be replaced (is the game or another program using it?). Nothing was changed."
	if fail_move or DirAccess.rename_absolute(stage, final_path) != OK:
		if not aside.is_empty() and DirAccess.rename_absolute(aside, dir.path_join(replaced)) != OK:
			return "The mod could not be moved into the Mods folder, and the old copy could not be put back: it is in %s." % aside
		return "The mod could not be moved into the Mods folder. The old copy was left as it was."
	if not aside.is_empty():
		UpdateStore.remove_tree(aside)
	return ""


## What an interrupted earlier import left behind. A staging folder (never a finished mod) is removed once it is a day old,
## so a second launcher that is unpacking right now keeps its own. An old copy set aside for a Replace is NEVER deleted
## here: when its original name is free (the launcher died before the new mod was moved in) it is put back; when the new
## mod is already in place it is left alone (hidden and harmless; the user's data is not ours to delete unasked).
static func _recover_leftovers(dir: String) -> void:
	for existing: String in DirAccess.get_directories_at(dir):
		if existing.begins_with(STAGING):
			var path: String = dir.path_join(existing)
			if Time.get_unix_time_from_system() - float(FileAccess.get_modified_time(path)) > stale_seconds:
				UpdateStore.remove_tree(path)
		elif existing.begins_with(OLD_COPY):
			var rest: String = existing.substr(OLD_COPY.length())
			var original: String = rest.substr(rest.find("-") + 1) if rest.contains("-") else ""
			if not original.is_empty() and clash(dir, original).is_empty() and not FileAccess.file_exists(dir.path_join(original)):
				DirAccess.rename_absolute(dir.path_join(existing), dir.path_join(original))

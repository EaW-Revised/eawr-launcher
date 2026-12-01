class_name ManualFolders
extends RefCounted
## Local folders the player added with "Add folder…" (issue 26), for layers outside the game's Mods folder and the
## Steam Workshop (for example a local voice layer). The launcher settings keep their absolute paths; every
## mods.discover sends them as manual_folders, and the service lists each one with source Manual.

const KEY: String = "manual_folders"


## The stored folders in the order they were added (forward slashes, no trailing slash). Malformed entries are skipped.
static func stored(names: LayerNames) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	var value: Variant = names.setting(KEY)
	if not value is Array:
		return result
	var entries: Array = value
	for entry: Variant in entries:
		var path: String = normalize(str(entry)) if entry is String else ""
		if path.is_absolute_path() and not contains(result, path):
			result.append(path)
	return result


## Stores `path` (normalised). True when it is stored afterwards, also when it already was.
static func add(names: LayerNames, path: String) -> bool:
	var folders: PackedStringArray = stored(names)
	var clean: String = normalize(path)
	if contains(folders, clean):
		return true
	folders.append(clean)
	return names.set_setting(KEY, Array(folders))


## Drops `path` from the settings. The key stays (possibly empty), so discovery keeps sending the list and the
## service drops the folder from its session sources too.
static func forget(names: LayerNames, path: String) -> bool:
	var kept: Array = []
	for folder: String in stored(names):
		if not same(folder, path):
			kept.append(folder)
	return names.set_setting(KEY, kept)


## mods.discover params with manual_folders added once the settings hold the key. A launcher that never used
## Add folder… sends exactly what it sent before.
static func discover_params(names: LayerNames, params: Dictionary = {}) -> Dictionary:
	if names == null or not names.setting(KEY) is Array:
		return params
	return params.merged({"manual_folders": Array(stored(names))})


## Forward slashes, `.`/`..` resolved, no trailing slash (a drive root keeps its "C:/").
static func normalize(path: String) -> String:
	var clean: String = path.strip_edges().replace("\\", "/").simplify_path()
	while clean.length() > 1 and clean.ends_with("/") and not clean.ends_with(":/"):
		clean = clean.left(clean.length() - 1)
	return clean


## Same folder: Windows paths compare without case, and the service's backslashes match forward slashes.
static func same(a: String, b: String) -> bool:
	var left: String = normalize(a)
	var right: String = normalize(b)
	if OS.get_name() == "Windows":
		return left.to_lower() == right.to_lower()
	return left == right


static func contains(folders: PackedStringArray, path: String) -> bool:
	for folder: String in folders:
		if same(folder, path):
			return true
	return false


## Why `path` cannot be added as a layer folder, or "" when it can: it must be an absolute path to a folder that
## exists, can be listed, and looks like a mod (a Data folder or XML files at its top level).
static func problem(path: String) -> String:
	var clean: String = normalize(path)
	if clean.is_empty():
		return "No folder was picked."
	if not clean.is_absolute_path():
		return "'%s' is not a full folder path." % clean
	if not DirAccess.dir_exists_absolute(clean):
		return "The folder '%s' does not exist." % clean
	var dir: DirAccess = DirAccess.open(clean)
	if dir == null:
		return "The folder '%s' cannot be read." % clean
	for sub: String in dir.get_directories():
		if sub.to_lower() == "data":
			return ""
	for file: String in dir.get_files():
		if file.get_extension().to_lower() == "xml":
			return ""
	return "'%s' does not look like a mod: it has no Data folder and no XML files. Pick the mod's own folder." % clean


## The discovered record whose root is `path`, or {}.
static func record_for(records: Array[Dictionary], path: String) -> Dictionary:
	for record: Dictionary in records:
		var root: String = str(record.get("root", ""))
		if not root.is_empty() and same(root, path):
			return record
	return {}

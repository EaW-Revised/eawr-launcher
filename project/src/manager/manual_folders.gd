class_name ManualFolders
extends RefCounted
## Local folders the player added with "Add folder…" (issue 26), for layers outside the game's Mods folder and the
## Steam Workshop (for example a local voice layer). The launcher settings keep their absolute paths; every
## mods.discover sends them as manual_folders, and the service lists each one with source Manual.
## A folder with Workshop content (`steamapps/workshop/content/32470`, for example copied from another computer) is
## sent as a Steam library instead, so its mods keep their Workshop ids, names and parent mods.

const KEY: String = "manual_folders"
const WORKSHOP_CONTENT: String = "steamapps/workshop/content/32470"


## The stored folders that discovery gets, in the order they were added (forward slashes, no trailing slash).
## Entries that are not full folder paths are left out here (see invalid()), so one bad entry cannot fail discovery.
static func stored(names: LayerNames) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	for path: String in _entries(names):
		if full_path(path):
			result.append(path)
	return result


## Stored entries that are not full folder paths (for example "/x" without a drive letter, hand-edited or copied
## from another system). They are not sent; the Add popup lists them so the player can Forget them.
static func invalid(names: LayerNames) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	for path: String in _entries(names):
		if not full_path(path):
			result.append(path)
	return result


## Every text entry, normalised and without duplicates, valid or not. Entries that are not text are dropped.
static func _entries(names: LayerNames) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	var value: Variant = names.setting(KEY)
	if not value is Array:
		return result
	var entries: Array = value
	for entry: Variant in entries:
		var path: String = normalize(str(entry)) if entry is String else ""
		if not path.is_empty() and not contains(result, path):
			result.append(path)
	return result


## A path the service accepts as a folder: on Windows it starts with a drive (letter, colon, slash) or a network
## share ("//server/share").
static func full_path(path: String) -> bool:
	if OS.get_name() != "Windows":
		return path.is_absolute_path()
	if path.begins_with("//"):
		return path.length() > 2
	var drive: String = path.left(1).to_upper()
	return path.length() >= 3 and drive >= "A" and drive <= "Z" and path.substr(1, 2) == ":/"


## Stores `path` (normalised). True when it is stored afterwards, also when it already was.
static func add(names: LayerNames, path: String) -> bool:
	var folders: PackedStringArray = _entries(names)
	var clean: String = normalize(path)
	if contains(folders, clean):
		return true
	folders.append(clean)
	return names.set_setting(KEY, Array(folders))


## Drops `path` from the settings. The key stays (possibly empty), so discovery keeps sending the list and the
## service drops the folder from its session sources too.
static func forget(names: LayerNames, path: String) -> bool:
	var kept: Array = []
	for folder: String in _entries(names):
		if not same(folder, path):
			kept.append(folder)
	return names.set_setting(KEY, kept)


## mods.discover params with manual_folders added once the settings hold the key. A launcher that never used
## Add folder… sends exactly what it sent before.
static func discover_params(names: LayerNames, params: Dictionary = {}) -> Dictionary:
	if names == null or not names.setting(KEY) is Array:
		return params
	var folders: Array[String] = []
	var libraries: Array[String] = []
	for path: String in stored(names):
		if workshop_library(path) == path:
			libraries.append(path)
		else:
			folders.append(path)
	return params.merged({"manual_folders": folders, "steam_libraries": libraries})


## The Steam library folder when `path` is one with Workshop content for the game, or lies inside one no deeper than
## a mod's own folder; "" for any other folder.
static func workshop_library(path: String) -> String:
	var clean: String = normalize(path)
	var content: int = clean.to_lower().rfind("/" + WORKSHOP_CONTENT)
	if content > 0:
		var inside: String = clean.substr(content + 1 + WORKSHOP_CONTENT.length())
		if inside.is_empty() or (inside.begins_with("/") and inside.substr(1).is_valid_int()):
			return clean.left(content)
		return ""
	var library: String = clean
	for part: String in ["content", "workshop", "steamapps"]:
		if library.get_file().to_lower() == part:
			library = library.get_base_dir()
	return library if full_path(library) and DirAccess.dir_exists_absolute(library.path_join(WORKSHOP_CONTENT)) else ""


## Forward slashes, `.`/`..` resolved, no trailing slash (a drive root keeps its slash).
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
	if not full_path(clean):
		return "'%s' is not a full folder path." % clean
	if not DirAccess.dir_exists_absolute(clean):
		return "The folder '%s' does not exist." % clean
	if not workshop_library(clean).is_empty():
		return ""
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


## `records` without a Manual record whose folder the Mods folder or the Workshop also lists (issue 127): that source
## wins, as when the folder is added, since it carries the Workshop id and update state.
static func without_doubles(records: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for record: Dictionary in records:
		var root: String = str(record.get("root", ""))
		var listed: bool = false
		for other: Dictionary in records:
			if str(other.get("kind", "")) != "manual" and not root.is_empty() and same(str(other.get("root", "")), root):
				listed = true
				break
		if str(record.get("kind", "")) != "manual" or not listed:
			result.append(record)
	return result

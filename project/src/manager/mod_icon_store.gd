class_name ModIconStore
extends Node
## Mod pictures for the list (24 px) and Details (120 px). Everything is loaded off the main thread,
## one mod at a time, scaled once and kept: the list never waits and nothing is read per frame.
## The worker sleeps on a semaphore, so an idle launcher costs nothing (#8860 idle target).
## Scaled copies go to the launcher's own cache folder, keyed by mod + file path + modified time.
## Safe to delete the folder; a changed file simply gets a new key.

signal icon_ready(key: String)

const SMALL: int = 24
const LARGE: int = 120
const CACHE_FOLDER: String = "user://launcher/icon-cache"
## The cache never holds more than this many scaled pictures; the oldest go first.
const CACHE_LIMIT: int = 300
const CACHE_PRUNE_EVERY: int = 25

var cache_folder: String = CACHE_FOLDER
var tiles: ModIconTiles = ModIconTiles.new()
var disk_reads: int = 0
var _small: Dictionary = {}
var _large: Dictionary = {}
var _source: Dictionary = {}
var _dimensions: Dictionary = {}
var _known: Dictionary = {}
## Keys asked for whose result has not come back yet; Refresh never re-asks those.
var _inflight: Dictionary = {}
var _jobs: Array[Dictionary] = []
var _done: Array[Dictionary] = []
var _mutex: Mutex = Mutex.new()
var _wake: Semaphore = Semaphore.new()
var _thread: Thread = null
var _quit: bool = false
var _saved_since_prune: int = 0


func _init() -> void:
	add_child(tiles)
	tiles.tile_ready.connect(func(key: String, _side: int) -> void: icon_ready.emit(key))


## Ask for a mod's pictures once; later calls for the same mod and root are free.
func request(key: String, root: String, modinfo_icon: String = "") -> void:
	var signature: String = root + "|" + modinfo_icon
	if key.is_empty() or _known.get(key) == signature:
		return
	_known[key] = signature
	if root.is_empty():
		return
	_inflight[key] = true
	_mutex.lock()
	_jobs.append({"key": key, "root": root, "icon": modinfo_icon})
	_mutex.unlock()
	_wake.post()


## Ask for an icon taken from fixed files (the base games' executables), first readable one wins. Once per key.
func request_files(key: String, files: PackedStringArray) -> void:
	var signature: String = "files|" + "|".join(files)
	if key.is_empty() or _known.get(key) == signature:
		return
	_known[key] = signature
	if files.is_empty():
		return
	_inflight[key] = true
	_mutex.lock()
	_jobs.append({"key": key, "files": files})
	_mutex.unlock()
	_wake.post()


## Refresh: forget every finished lookup that ended without a picture (an initials tile), so the next request for that
## mod looks again; files may have arrived or changed since. Mods that have a picture, and lookups still running, stay
## known, so a normal Refresh reads nothing more from disk for them.
func forget_pictureless() -> void:
	for key: String in _known.keys():
		if not has_picture(key) and not _inflight.has(key):
			_known.erase(key)


## The one worker thread starts when the store enters the tree and is joined when it leaves. Jobs
## requested before that wait in the queue.
func _enter_tree() -> void:
	if _thread != null:
		return
	_mutex.lock()
	_quit = false
	_mutex.unlock()
	_thread = Thread.new()
	_thread.start(_work)


func small_texture(key: String, mod_name: String) -> Texture2D:
	return _small.get(key, null) if _small.has(key) else _tile(key, mod_name, SMALL)


func large_texture(key: String, mod_name: String) -> Texture2D:
	if _large.has(key):
		return _large[key]
	if _small.has(key):
		return _small[key]
	return _tile(key, mod_name, LARGE)


func has_picture(key: String) -> bool:
	return _small.has(key) or _large.has(key)


## Where the picture came from (file name only), or "" when the mod shows an initials tile.
func source_of(key: String) -> String:
	return str(_source.get(key, ""))


func dimensions_of(key: String) -> Vector2i:
	return _dimensions.get(key, Vector2i.ZERO)


func _tile(key: String, mod_name: String, side: int) -> Texture2D:
	if ModIconFiles.BLANK_INSTEAD_OF_TILE:
		return null
	return tiles.texture(key, mod_name, side)


## The worker's whole job for one mod; also what the tests call directly.
func load_now(job: Dictionary) -> Dictionary:
	var root: String = str(job.get("root", ""))
	var icon: String = str(job.get("icon", ""))
	var seen: Dictionary = {}
	var fixed: Variant = job.get("files")
	var small_paths: PackedStringArray = fixed if fixed is PackedStringArray else ModIconFiles.candidates(root, icon, true)
	var large_paths: PackedStringArray = fixed if fixed is PackedStringArray else ModIconFiles.candidates(root, icon, false)
	var small: Image = _first(job, small_paths, SMALL, seen)
	var large: Image = _first(job, large_paths, LARGE, seen)
	return {"key": str(job.get("key", "")), "small": small, "large": large,
		"source": str(seen.get("source", "")), "dimensions": seen.get("dimensions", Vector2i.ZERO)}


func _first(job: Dictionary, paths: PackedStringArray, side: int, seen: Dictionary) -> Image:
	var key: String = str(job.get("key", ""))
	for path: String in paths:
		var cached: String = _cache_file(key, path, side)
		if FileAccess.file_exists(cached):
			var kept: Image = Image.load_from_file(cached)
			if kept != null and not kept.is_empty():
				seen["source"] = path.get_file()
				seen["dimensions"] = _cached_dimensions(cached, path)
				return kept
		# An .ico or .exe holds several sizes and gives its best one per side, so those are read per side.
		var several: bool = ["ico", "exe"].has(path.get_extension().to_lower())
		var seen_key: String = path + ("|%s" % side if several else "")
		var image: Image = seen.get(seen_key)
		if image == null:
			disk_reads += 1
			image = PeIconReader.load_icon(path, side) if path.get_extension().to_lower() == "exe" else ModIconFiles.load_image(path, side)
		if image == null:
			continue
		seen[seen_key] = image
		var scaled: Image = ModIconFiles.fit_square(image, side)
		_save(scaled, cached, image.get_size())
		seen["source"] = path.get_file()
		seen["dimensions"] = image.get_size()
		return scaled
	return null


func _cached_dimensions(cached: String, path: String) -> Vector2i:
	var meta: FileAccess = FileAccess.open(cached + ".size", FileAccess.READ)
	if meta != null:
		var parts: PackedStringArray = meta.get_as_text().split("x")
		if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
			return Vector2i(parts[0].to_int(), parts[1].to_int())
	# Older cache entries have no size metadata; read their source once.
	return _file_dimensions(path)


func _file_dimensions(path: String) -> Vector2i:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > ModIconFiles.MAX_BYTES:
		return Vector2i.ZERO
	var bytes: PackedByteArray = file.get_buffer(file.get_length())
	return ModIconFiles.dimensions(bytes, ModIconFiles.sniff(bytes))


## Cache files live under user:// only; anywhere else nothing is written.
func _save(image: Image, file: String, original_size: Vector2i = Vector2i.ZERO) -> void:
	if not cache_folder.begins_with("user://"):
		return
	DirAccess.make_dir_recursive_absolute(cache_folder)
	image.save_png(file)
	var meta: FileAccess = FileAccess.open(file + ".size", FileAccess.WRITE)
	if meta != null:
		meta.store_string("%sx%s" % [original_size.x, original_size.y])
	_saved_since_prune += 1
	if _saved_since_prune >= CACHE_PRUNE_EVERY:
		prune_cache()


## Keeps at most CACHE_LIMIT pictures, deleting the oldest by modified time. Only .png files directly
## inside the cache folder are ever touched.
func prune_cache(limit: int = CACHE_LIMIT) -> void:
	_saved_since_prune = 0
	if not cache_folder.begins_with("user://") or not DirAccess.dir_exists_absolute(cache_folder):
		return
	var ages: Dictionary = {}
	var paths: PackedStringArray = PackedStringArray()
	for name: String in DirAccess.get_files_at(cache_folder):
		if name.get_extension() == "png":
			var path: String = cache_folder.path_join(name)
			ages[path] = FileAccess.get_modified_time(path)
			paths.append(path)
	if paths.size() <= limit:
		return
	var ordered: Array = Array(paths)
	ordered.sort_custom(func(first: String, second: String) -> bool:
		var first_time: int = ages[first]
		var second_time: int = ages[second]
		return first_time < second_time)
	for index: int in paths.size() - limit:
		var doomed: String = ordered[index]
		DirAccess.remove_absolute(doomed)
		DirAccess.remove_absolute(doomed + ".size")


func _cache_file(key: String, path: String, side: int) -> String:
	var stamp: String = "%s|%s|%s|%s" % [key, path, FileAccess.get_modified_time(path), side]
	return cache_folder.path_join(stamp.md5_text() + ".png")


func _work() -> void:
	while true:
		_wake.wait()
		_mutex.lock()
		var quitting: bool = _quit
		var job: Dictionary = {}
		if not quitting and not _jobs.is_empty():
			job = _jobs.pop_front()
		_mutex.unlock()
		if quitting:
			return
		if job.is_empty():
			continue
		var result: Dictionary = load_now(job)
		_mutex.lock()
		_done.append(result)
		_mutex.unlock()
		_deliver.call_deferred()


func _deliver() -> void:
	_mutex.lock()
	var results: Array[Dictionary] = _done.duplicate()
	_done.clear()
	_mutex.unlock()
	for result: Dictionary in results:
		apply(result)


func apply(result: Dictionary) -> void:
	var key: String = str(result.get("key", ""))
	_inflight.erase(key)
	var small: Image = result.get("small")
	var large: Image = result.get("large")
	if small == null and large == null:
		return
	if small != null:
		_small[key] = ImageTexture.create_from_image(small)
	if large != null:
		_large[key] = ImageTexture.create_from_image(large)
	_source[key] = str(result.get("source", ""))
	_dimensions[key] = result.get("dimensions", Vector2i.ZERO)
	icon_ready.emit(key)


func _exit_tree() -> void:
	if _thread != null:
		_mutex.lock()
		_quit = true
		_mutex.unlock()
		_wake.post()
		_thread.wait_to_finish()
		_thread = null

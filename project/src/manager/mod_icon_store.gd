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

var cache_folder: String = CACHE_FOLDER
var tiles: ModIconTiles = ModIconTiles.new()
var disk_reads: int = 0
var _small: Dictionary = {}
var _large: Dictionary = {}
var _source: Dictionary = {}
var _known: Dictionary = {}
var _jobs: Array[Dictionary] = []
var _done: Array[Dictionary] = []
var _mutex: Mutex = Mutex.new()
var _wake: Semaphore = Semaphore.new()
var _thread: Thread = null
var _quit: bool = false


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
	_mutex.lock()
	_jobs.append({"key": key, "root": root, "icon": modinfo_icon})
	_mutex.unlock()
	if _thread == null and is_inside_tree():
		_thread = Thread.new()
		_thread.start(_work)
	_wake.post()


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


func _tile(key: String, mod_name: String, side: int) -> Texture2D:
	if ModIconFiles.BLANK_INSTEAD_OF_TILE:
		return null
	return tiles.texture(key, mod_name, side)


## The worker's whole job for one mod; also what the tests call directly.
func load_now(job: Dictionary) -> Dictionary:
	var root: String = str(job.get("root", ""))
	var icon: String = str(job.get("icon", ""))
	var seen: Dictionary = {}
	var small: Image = _first(job, ModIconFiles.candidates(root, icon, true), SMALL, seen)
	var large: Image = _first(job, ModIconFiles.candidates(root, icon, false), LARGE, seen)
	return {"key": str(job.get("key", "")), "small": small, "large": large,
		"source": str(seen.get("source", ""))}


func _first(job: Dictionary, paths: PackedStringArray, side: int, seen: Dictionary) -> Image:
	var key: String = str(job.get("key", ""))
	for path: String in paths:
		var cached: String = _cache_file(key, path, side)
		if FileAccess.file_exists(cached):
			var kept: Image = Image.load_from_file(cached)
			if kept != null and not kept.is_empty():
				seen["source"] = path.get_file()
				return kept
		var image: Image = seen.get(path)
		if image == null:
			disk_reads += 1
			image = ModIconFiles.load_image(path)
		if image == null:
			continue
		seen[path] = image
		var scaled: Image = ModIconFiles.fit_square(image, side)
		DirAccess.make_dir_recursive_absolute(cache_folder)
		scaled.save_png(cached)
		seen["source"] = path.get_file()
		return scaled
	return null


func _cache_file(key: String, path: String, side: int) -> String:
	var stamp: String = "%s|%s|%s|%s" % [key, path, FileAccess.get_modified_time(path), side]
	return cache_folder.path_join(stamp.md5_text() + ".png")


func _work() -> void:
	while true:
		_wake.wait()
		_mutex.lock()
		var quitting: bool = _quit
		var job: Dictionary = _jobs.pop_front() if not _jobs.is_empty() else {}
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
	var small: Image = result.get("small")
	var large: Image = result.get("large")
	if small == null and large == null:
		return
	if small != null:
		_small[key] = ImageTexture.create_from_image(small)
	if large != null:
		_large[key] = ImageTexture.create_from_image(large)
	_source[key] = str(result.get("source", ""))
	icon_ready.emit(key)


func _exit_tree() -> void:
	if _thread != null:
		_mutex.lock()
		_quit = true
		_mutex.unlock()
		_wake.post()
		_thread.wait_to_finish()
		_thread = null

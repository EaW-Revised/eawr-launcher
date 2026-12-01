class_name UpdateStage
extends RefCounted
## Archive check and extraction into a NEW folder, then a per-file hash check against the manifest.
## UpdateClient runs all of it on a worker thread through run(); `job` (optional) carries progress and Cancel.

const BUFFER: int = 1048576
const CANCELLED: String = "cancelled"


## Thread entry: the archive check, then extraction and the per-file check, published through `job`. The result is
## {"ok", "error", "archive_bad": true when the archive itself failed its size or hash, "cancelled"}. A cancel at any
## point leaves `target` absent. Reads nothing but its arguments, so the main thread may go on meanwhile.
static func run(zip_path: String, manifest: Dictionary, target: String, job: ZipImportJob) -> void:
	job.set_total(work_bytes(manifest))
	var result: Dictionary = check_archive(zip_path, manifest, job)
	var archive_bad: bool = not UpdateData.flag(result["ok"])
	if not archive_bad:
		result = extract_and_verify(zip_path, manifest, target, job)
	var cancelled: bool = job.is_cancelled() and not UpdateData.flag(result["ok"])
	if cancelled:
		UpdateStore.remove_tree(target)
		result = _fail(CANCELLED)
	result["archive_bad"] = archive_bad and not cancelled
	result["cancelled"] = cancelled
	job.finish(result)


## The bytes run() reads: the archive once (its hash), every file once extracted and once more for its hash.
static func work_bytes(manifest: Dictionary) -> int:
	var expanded: int = 0
	for entry: Variant in manifest["files"]:
		expanded += UpdateData.integer(UpdateData.dict(entry)["size"])
	return UpdateData.integer(UpdateData.dict(manifest["archive"])["size"]) + 2 * expanded


## SHA-256 of a file read in BUFFER pieces (the same hex text as FileAccess.get_sha256). Counts the bytes into `job`
## and returns "" when the file cannot be read or the job is cancelled.
static func file_sha256(path: String, job: ZipImportJob = null) -> String:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	var left: int = file.get_length()
	while left > 0:
		if job != null and job.is_cancelled():
			return ""
		var chunk: PackedByteArray = file.get_buffer(mini(BUFFER, left))
		if chunk.is_empty():
			return ""
		context.update(chunk)
		left -= chunk.size()
		if job != null:
			job.add_done(chunk.size())
	return context.finish().hex_encode()


## {"ok": bool, "error": String}. The zip's size and SHA-256 must match the manifest archive entry.
static func check_archive(zip_path: String, manifest: Dictionary, job: ZipImportJob = null) -> Dictionary:
	var archive: Dictionary = manifest["archive"]
	var file: FileAccess = FileAccess.open(zip_path, FileAccess.READ)
	if file == null:
		return _fail("the downloaded archive cannot be read")
	var size: int = file.get_length()
	file.close()
	if size != UpdateData.integer(archive["size"]):
		return _fail("the archive has the wrong size")
	if file_sha256(zip_path, job) != str(archive["sha256"]):
		return _fail("the archive hash does not match the manifest")
	return {"ok": true, "error": ""}


## Extracts the archive's single top folder into `target` (which must not exist), then verifies every file.
## Any entry outside the manifest, unsafe path, case collision, missing file or hash difference removes `target`.
static func extract_and_verify(zip_path: String, manifest: Dictionary, target: String, job: ZipImportJob = null) -> Dictionary:
	if DirAccess.dir_exists_absolute(target):
		return _fail("the staging folder already exists")
	var wanted: Dictionary = {}
	for entry: Variant in manifest["files"]:
		var item: Dictionary = entry
		wanted[str(item["path"])] = item
	var reader: ZIPReader = ZIPReader.new()
	if reader.open(zip_path) != OK:
		return _fail("the archive is not a readable zip")
	var result: Dictionary = _extract(reader, wanted, target, job)
	reader.close()
	if result["ok"]:
		result = verify_tree(manifest, target, job)
	if not result["ok"]:
		UpdateStore.remove_tree(target)
	return result


static func _extract(reader: ZIPReader, wanted: Dictionary, target: String, job: ZipImportJob) -> Dictionary:
	var top: String = ""
	var done: Dictionary = {}
	var total: int = 0
	for name: String in reader.get_files():
		if name.ends_with("/"):
			continue
		if job != null and job.is_cancelled():
			return _fail(CANCELLED)
		var slash: int = name.find("/")
		if slash <= 0:
			return _fail("the archive has a file outside its top folder: " + name.left(80))
		if top.is_empty():
			top = name.substr(0, slash)
		elif name.substr(0, slash) != top:
			return _fail("the archive has more than one top folder")
		var relative: String = name.substr(slash + 1)
		if not UpdateRules.is_safe_relative(relative) or not wanted.has(relative):
			return _fail("the archive holds a file the manifest does not list: " + relative.left(80))
		if done.has(relative.to_lower()):
			return _fail("the archive repeats a file: " + relative.left(80))
		done[relative.to_lower()] = true
		var bytes: PackedByteArray = reader.read_file(name)
		total += bytes.size()
		if total > UpdateManifest.MAX_EXPANDED or bytes.size() != UpdateData.integer(wanted[relative]["size"]):
			return _fail("a file has the wrong size: " + relative.left(80))
		var destination: String = target.path_join(relative)
		if DirAccess.make_dir_recursive_absolute(destination.get_base_dir()) != OK:
			return _fail("cannot create a folder for " + relative.left(80))
		var out: FileAccess = FileAccess.open(destination, FileAccess.WRITE)
		if out == null:
			return _fail("cannot write " + relative.left(80))
		out.store_buffer(bytes)
		out.close()
		if job != null:
			job.add_done(bytes.size())
	return {"ok": true, "error": ""}


## Every manifest file exists with the stated size and SHA-256, and nothing else is in the folder.
static func verify_tree(manifest: Dictionary, target: String, job: ZipImportJob = null) -> Dictionary:
	var expected: Dictionary = {}
	for entry: Variant in manifest["files"]:
		var item: Dictionary = entry
		var path: String = str(item["path"])
		expected[path] = true
		var full: String = target.path_join(path)
		var file: FileAccess = FileAccess.open(full, FileAccess.READ)
		if file == null:
			return _fail("a listed file is missing: " + path.left(80))
		var size: int = file.get_length()
		file.close()
		if size != UpdateData.integer(item["size"]) or file_sha256(full, job) != str(item["sha256"]):
			return _fail("a file does not match its hash: " + path.left(80))
	for found: String in list_files(target):
		if not expected.has(found):
			return _fail("an unexpected file is present: " + found.left(80))
	return {"ok": true, "error": ""}


static func list_files(base: String, prefix: String = "") -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	var here: String = base.path_join(prefix) if not prefix.is_empty() else base
	for file_name: String in DirAccess.get_files_at(here):
		names.append(file_name if prefix.is_empty() else prefix + "/" + file_name)
	for folder: String in DirAccess.get_directories_at(here):
		names.append_array(list_files(base, folder if prefix.is_empty() else prefix + "/" + folder))
	return names


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}

extends TestCase
## The whole-file work of an archive download runs on a worker thread (launcher#128): a large kept archive is hashed
## while the main loop keeps turning, a kept part or .next still resumes as a verified download, the copy fallback
## hashes each file once, and a cancel half way leaves every file as it was (nothing half placed). No network: the
## kept files are accepted before any request, and the one request made goes to a refused address.
## Everything happens in temporary folders under user://.

const BIG_BYTES: int = 24 * 1048576
const REFUSED_URL: String = "https://evil.example/x.zip"


## A file of random (incompressible) bytes; returns its SHA-256.
func _big_file(path: String, size: int = BIG_BYTES) -> String:
	var bytes: PackedByteArray = Crypto.new().generate_random_bytes(size)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


func _length(path: String) -> int:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return -1
	var size: int = file.get_length()
	file.close()
	return size


## Polls like the main loop does (one poll per frame) until the job is done; returns how many polls saw work in
## progress and the joined result.
func _drive(work: UpdateFileWork, job: ZipImportJob) -> Dictionary:
	var polls: int = 0
	var mid_way: int = 0
	while not job.is_finished():
		polls += 1
		var state: Dictionary = job.progress()
		var done: int = UpdateData.integer(state["done"])
		if done > 0 and done < UpdateData.integer(state["total"]):
			mid_way += 1
		OS.delay_msec(1)
	return {"polls": polls, "mid_way": mid_way, "result": work.finish(job), "done": UpdateData.integer(job.progress()["done"])}


func test_the_hash_of_a_large_archive_is_polled_while_it_runs() -> void:
	var base: String = UpdateFixture.temp_dir("download-thread-poll")
	var part: String = base.path_join("a.zip.part")
	var sha: String = _big_file(part)
	var work: UpdateFileWork = UpdateFileWork.new()
	var job: ZipImportJob = work.start(UpdateFileWork.hash_job.bind(part))
	check(job != null and work.is_running(), "the worker thread started")
	var driven: Dictionary = _drive(work, job)
	check_equal(str(UpdateData.dict(driven["result"])["sha256"]), sha, "the threaded hash")
	check(UpdateData.integer(driven["mid_way"]) >= 3, "the main thread polled while the hash ran (%d of %d polls)" % [
		driven["mid_way"], driven["polls"]])
	check_equal(UpdateData.integer(driven["done"]), BIG_BYTES, "the file is read once")
	check(not work.is_running(), "the thread is joined")


func test_a_large_kept_archive_does_not_stall_the_main_loop() -> void:
	var base: String = UpdateFixture.temp_dir("download-thread-loop")
	var part: String = base.path_join("a.zip.part")
	var sha: String = _big_file(part)
	var download: UpdateDownload = UpdateDownload.new()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var frames: Array[int] = [0]
	var tick: Callable = func() -> void: frames[0] += 1
	tree.process_frame.connect(tick)
	var shown: Array[float] = []
	download.progressed.connect(func(fraction: float) -> void: shown.append(fraction))
	var answer: Dictionary = await download.download_archive(REFUSED_URL, part, BIG_BYTES, sha)
	tree.process_frame.disconnect(tick)
	check(UpdateData.flag(answer["ok"]), "the kept archive is accepted: " + str(answer["error"]))
	check_equal(str(answer.get("path", "")), part, "the kept part itself")
	check(frames[0] >= 3, "frames went on while the archive was hashed (%d)" % frames[0])
	check(shown.is_empty(), "the start-up hash is not shown as download progress (launcher#132)")
	check(not download.file_work.is_running(), "the thread is joined")
	download.free()


func test_a_kept_part_or_next_still_resumes_verified() -> void:
	var base: String = UpdateFixture.temp_dir("download-thread-resume")
	var part: String = base.path_join("a.zip.part")
	var size: int = 3 * 1048576
	var sha: String = _big_file(part + ".next", size)
	_big_file(part, 1000)
	UpdateJsonFile.write(part + ".json", {"sha256": sha, "size": size})
	var download: UpdateDownload = UpdateDownload.new()
	var answer: Dictionary = await download.download_archive(REFUSED_URL, part, size, sha)
	check(UpdateData.flag(answer["ok"]), "a complete kept .next is accepted: " + str(answer["error"]))
	check_equal(str(answer.get("path", "")), part + ".next", "the kept .next itself")
	check_equal(_length(part), 1000, "the partial part is left alone")
	# A kept part of the full size but other bytes is not accepted: it is dropped and the download starts again.
	DirAccess.remove_absolute(part + ".next")
	_big_file(part, size)
	answer = await download.download_archive(REFUSED_URL, part, size, sha)
	check(not UpdateData.flag(answer["ok"]) and UpdateData.flag(answer.get("refused")), "a wrong kept part goes to the network")
	check(not FileAccess.file_exists(part), "the wrong full-size part is removed")
	download.free()


func test_a_cancel_while_a_kept_archive_is_hashed_changes_nothing() -> void:
	var base: String = UpdateFixture.temp_dir("download-thread-cancel")
	var part: String = base.path_join("a.zip.part")
	var sha: String = _big_file(part)
	UpdateJsonFile.write(part + ".json", {"sha256": sha, "size": BIG_BYTES})
	var download: UpdateDownload = UpdateDownload.new()
	download.file_work.cancel_after_bytes = BIG_BYTES / 2
	var answer: Dictionary = await download.download_archive(REFUSED_URL, part, BIG_BYTES, sha)
	check(not UpdateData.flag(answer["ok"]) and UpdateData.flag(answer.get("cancelled")), "a cancel half way is reported")
	check(not UpdateData.flag(answer.get("refused")), "nothing was requested after the cancel")
	check_equal(_length(part), BIG_BYTES, "the kept archive is untouched")
	check(FileAccess.file_exists(part + ".json"), "the sidecar stays")
	check(not FileAccess.file_exists(part + ".next"), "no response file was opened")
	# Cancel from the main thread (the Cancel button) on the first frame of the hash.
	download.file_work.cancel_after_bytes = -1
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.process_frame.connect(download.cancel, CONNECT_ONE_SHOT)
	answer = await download.download_archive(REFUSED_URL, part, BIG_BYTES, sha)
	check(UpdateData.flag(answer.get("cancelled")), "Cancel stops the hash")
	check_equal(_length(part), BIG_BYTES, "the kept archive is untouched after Cancel")
	check(not download.file_work.is_running(), "the thread is joined after Cancel")
	# The next try (no cancel) still accepts it.
	answer = await download.download_archive(REFUSED_URL, part, BIG_BYTES, sha)
	check(UpdateData.flag(answer["ok"]), "the next try verifies the kept archive")
	download.free()


func test_the_copy_fallback_hashes_each_file_once() -> void:
	var base: String = UpdateFixture.temp_dir("download-thread-copy")
	var source: String = base.path_join("a.zip.part.next")
	var target: String = base.path_join("a.zip.part")
	var sha: String = _big_file(source)
	var work: UpdateFileWork = UpdateFileWork.new()
	var driven: Dictionary = _drive(work, work.start(UpdateFileWork.copy_job.bind(source, target)))
	var result: Dictionary = driven["result"]
	check(UpdateData.flag(result["verified"]), "the copy is verified")
	check_equal(str(result["source_sha256"]), sha, "the source hash is passed on")
	check_equal(FileAccess.get_sha256(target), sha, "the copy has the same bytes")
	check_equal(UpdateData.integer(driven["done"]), 2 * BIG_BYTES, "source read once (copied and hashed), target read once")
	check(UpdateData.integer(driven["mid_way"]) >= 3, "the main thread polled while the copy ran")


func test_a_cancel_half_way_through_the_copy_places_nothing() -> void:
	var base: String = UpdateFixture.temp_dir("download-thread-copy-cancel")
	var source: String = base.path_join("a.zip.part.next")
	var target: String = base.path_join("a.zip.part")
	var sha: String = _big_file(source)
	var work: UpdateFileWork = UpdateFileWork.new()
	# Half way through the copy, and half way through the check of the copy.
	for cut: int in [BIG_BYTES / 2, BIG_BYTES + BIG_BYTES / 2]:
		work.cancel_after_bytes = cut
		var result: Dictionary = _drive(work, work.start(UpdateFileWork.copy_job.bind(source, target)))["result"]
		check(UpdateData.flag(result["cancelled"]) and not UpdateData.flag(result["verified"]), "cancelled after %d bytes" % cut)
		check(not FileAccess.file_exists(target), "no half-placed copy after %d bytes" % cut)
		check_equal(FileAccess.get_sha256(source), sha, "the source is untouched after %d bytes" % cut)


func test_a_cancel_in_the_windows_copy_fallback_keeps_the_response() -> void:
	var part: String = UpdateFixture.temp_dir("download-thread-locked").path_join("a.zip.part")
	var sha: String = _big_file(part + ".next")
	var lock: FileAccess = FileAccess.open(part + ".next", FileAccess.READ)
	var download: UpdateDownload = UpdateDownload.new()
	download.file_work.cancel_after_bytes = BIG_BYTES / 2
	var answer: Dictionary = {"ok": true, "status": 200, "headers": {}, "body": PackedByteArray(), "error": ""}
	answer = await download._merge(answer, part, part + ".next", 0, BIG_BYTES, sha)
	if OS.get_name() == "Windows":
		check(UpdateData.flag(answer.get("cancelled")) and not UpdateData.flag(answer["ok"]), "the copy fallback was cancelled")
		check(not FileAccess.file_exists(part), "no half-placed part")
		check_equal(_length(part + ".next"), BIG_BYTES, "the response is kept for the next try")
	else:
		check(UpdateData.flag(answer["ok"]), "the rename placed the response")
	lock.close()
	download.free()


class RefusePlace extends UpdateDownload:
	func _place(_source: String, _target: String) -> Dictionary:
		return {"ok": false, "cancelled": false, "error": "locked", "source_sha256": ""}


class UnreadableHash extends UpdateFileWork:
	func hash_file(_path: String, _stop: Callable) -> Dictionary:
		return {"sha256": "", "cancelled": false}


func test_failed_adoption_keeps_partial_next_for_a_later_resume() -> void:
	var part: String = UpdateFixture.temp_dir("adopt-refused").path_join("a.zip.part")
	_big_file(part + ".next", 1000)
	UpdateJsonFile.write(part + ".json", {"sha256": "abc", "size": 2000})
	var download: RefusePlace = RefusePlace.new()
	var answer: Dictionary = await download.download_archive(REFUSED_URL, part, 2000, "abc")
	check(not UpdateData.flag(answer["ok"]), "failed adoption reports failure")
	check_equal(_length(part + ".next"), 1000, "the partial response remains")
	check(not FileAccess.file_exists(part), "no empty replacement")
	download.free()
	var retry: UpdateDownload = UpdateDownload.new()
	await retry.download_archive(REFUSED_URL, part, 2000, "abc")
	check_equal(_length(part), 1000, "next attempt adopts the saved prefix")
	retry.free()


func test_unreadable_full_part_is_preserved() -> void:
	var part: String = UpdateFixture.temp_dir("unreadable-hash").path_join("a.zip.part")
	var sha: String = _big_file(part, 1000)
	var download: UpdateDownload = UpdateDownload.new()
	download.file_work = UnreadableHash.new()
	var answer: Dictionary = await download.download_archive(REFUSED_URL, part, 1000, sha)
	check(not UpdateData.flag(answer["ok"]) and not UpdateData.flag(answer.get("refused")), "read failure stops before network")
	check_equal(FileAccess.get_sha256(part), sha, "unreadable data is preserved")
	download.free()

extends TestCase
## The archive check and extraction after an update download run on a worker thread (launcher#58): the main loop
## keeps turning while a large archive is hashed and unpacked, the result is the same as the old synchronous one, and a
## cancel half way leaves no half-applied update. Everything happens in temporary folders under user://.

const BIG_FILES: int = 6
const BIG_FILE_BYTES: int = 3 * 1048576


## A player tree with a few large incompressible files (about 18 MB) next to the small fixture files.
func _big(name: String) -> Dictionary:
	var base: String = UpdateFixture.temp_dir(name)
	var zip: String = base.path_join(UpdateFixture.ARCHIVE)
	var contents: Dictionary = {}
	for path: String in UpdateFixture.files():
		contents[path] = str(UpdateFixture.files()[path]).to_utf8_buffer()
	var crypto: Crypto = Crypto.new()
	for index: int in BIG_FILES:
		contents["Revised/Data/Art/big%d.bin" % index] = crypto.generate_random_bytes(BIG_FILE_BYTES)
	var packer: ZIPPacker = ZIPPacker.new()
	packer.open(zip)
	var entries: Array[Dictionary] = []
	for path: String in contents:
		var bytes: PackedByteArray = contents[path]
		packer.start_file(UpdateFixture.TOP + "/" + path)
		packer.write_file(bytes)
		packer.close_file()
		var context: HashingContext = HashingContext.new()
		context.start(HashingContext.HASH_SHA256)
		context.update(bytes)
		entries.append({"path": path, "size": bytes.size(), "sha256": context.finish().hex_encode(),
			"component": UpdateFixture.component_of(path)})
	packer.close()
	var manifest: Dictionary = UpdateFixture.manifest({}, zip)
	manifest["files"] = entries
	return {"base": base, "zip": zip, "manifest": manifest}


func _client(base: String, manifest: Dictionary) -> UpdateClient:
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(base.path_join("settings.json")),
		UpdateStore.new(base.path_join("updates")), UpdateDownload.new())
	client.manifest = manifest
	return client


func _free(client: UpdateClient) -> void:
	client.download.free()
	client.free()


## Polls like the main loop does (one poll per frame) until the job is done; returns how many polls saw work in
## progress (some bytes done, not all) and whether progress only went up.
func _drive(client: UpdateClient, job: ZipImportJob, cancel_at_poll: int = -1) -> Dictionary:
	var polls: int = 0
	var mid_way: int = 0
	var last: int = -1
	var monotonic: bool = true
	while not job.is_finished():
		polls += 1
		if polls == cancel_at_poll:
			client.stager.cancel()
		var state: Dictionary = job.progress()
		var done: int = UpdateData.integer(state["done"])
		if done > 0 and done < UpdateData.integer(state["total"]):
			mid_way += 1
		monotonic = monotonic and done >= last
		last = done
		OS.delay_msec(1)
	return {"polls": polls, "mid_way": mid_way, "monotonic": monotonic, "result": client.stager.finish(job)}


func test_the_chunked_hash_is_the_same_text_as_the_engine_hash() -> void:
	var fixture: Dictionary = _big("stage-thread-hash")
	var zip: String = str(fixture["zip"])
	check_equal(UpdateStage.file_sha256(zip), FileAccess.get_sha256(zip), "archive hash")
	var empty: String = str(fixture["base"]).path_join("empty.bin")
	FileAccess.open(empty, FileAccess.WRITE).close()
	check_equal(UpdateStage.file_sha256(empty), FileAccess.get_sha256(empty), "empty file hash")
	check_equal(UpdateStage.file_sha256(str(fixture["base"]).path_join("missing.bin")), "", "a missing file has no hash")


func test_a_large_archive_is_checked_and_extracted_while_the_main_loop_keeps_turning() -> void:
	var fixture: Dictionary = _big("stage-thread-loop")
	var manifest: Dictionary = fixture["manifest"]
	var client: UpdateClient = _client(str(fixture["base"]), manifest)
	var target: String = str(fixture["base"]).path_join("out.new")
	var job: ZipImportJob = client.stager.start(str(fixture["zip"]), client.manifest, target)
	check(job != null, "the worker thread started")
	check(client.stager.is_running(), "the client says it is staging")
	var driven: Dictionary = _drive(client, job)
	var result: Dictionary = driven["result"]
	check(UpdateData.flag(result["ok"]), "staged: " + str(result.get("error")))
	check(UpdateData.integer(driven["mid_way"]) >= 3,
		"the main loop polled while the work was under way (%d of %d polls)" % [driven["mid_way"], driven["polls"]])
	check(UpdateData.flag(driven["monotonic"]), "progress only goes up")
	check_equal(UpdateData.integer(job.progress()["done"]), UpdateStage.work_bytes(manifest), "every byte counted")
	check(not client.stager.is_running(), "the thread is joined")
	_free(client)


func test_the_threaded_result_is_identical_to_the_synchronous_one() -> void:
	var fixture: Dictionary = _big("stage-thread-same")
	var manifest: Dictionary = fixture["manifest"]
	var before: String = str(fixture["base"]).path_join("sync")
	check(UpdateData.flag(UpdateStage.check_archive(str(fixture["zip"]), manifest)["ok"]), "synchronous archive check")
	check(UpdateData.flag(UpdateStage.extract_and_verify(str(fixture["zip"]), manifest, before)["ok"]), "synchronous extraction")
	var client: UpdateClient = _client(str(fixture["base"]), manifest)
	var after: String = str(fixture["base"]).path_join("thread")
	var result: Dictionary = _drive(client, client.stager.start(str(fixture["zip"]), client.manifest, after))["result"]
	check(UpdateData.flag(result["ok"]), "threaded extraction: " + str(result.get("error")))
	var old_files: PackedStringArray = UpdateStage.list_files(before)
	var new_files: PackedStringArray = UpdateStage.list_files(after)
	old_files.sort()
	new_files.sort()
	check_equal(new_files, old_files, "the same files")
	for path: String in old_files:
		check_equal(FileAccess.get_sha256(after.path_join(path)), FileAccess.get_sha256(before.path_join(path)), "same bytes: " + path)
	_free(client)


func test_a_cancel_half_way_leaves_no_half_applied_update() -> void:
	var fixture: Dictionary = _big("stage-thread-cancel")
	var manifest: Dictionary = fixture["manifest"]
	var archive_size: int = UpdateData.integer(UpdateData.dict(manifest["archive"])["size"])
	var client: UpdateClient = _client(str(fixture["base"]), manifest)
	# During the archive hash, half way through extraction, and half way through the per-file hashes.
	var cuts: Array[int] = [archive_size / 2, archive_size + BIG_FILE_BYTES * 2, UpdateStage.work_bytes(manifest) - BIG_FILE_BYTES]
	for cut: int in cuts:
		var target: String = str(fixture["base"]).path_join("cut-%d.new" % cut)
		client.stager.cancel_after_bytes = cut
		var result: Dictionary = _drive(client, client.stager.start(str(fixture["zip"]), client.manifest, target))["result"]
		check(not UpdateData.flag(result["ok"]) and UpdateData.flag(result["cancelled"]), "cancelled after %d bytes" % cut)
		check(not UpdateData.flag(result["archive_bad"]), "a cancel is not a bad archive (no new download) at %d" % cut)
		check(not DirAccess.dir_exists_absolute(target), "no half-extracted folder after %d bytes" % cut)
	check(FileAccess.file_exists(str(fixture["zip"])), "the downloaded archive is kept for the next try")
	check_equal(UpdateData.integer(FileAccess.open(str(fixture["zip"]), FileAccess.READ).get_length()), archive_size, "archive untouched")
	# Cancel from the main thread (the Cancel button) while the worker runs.
	client.stager.cancel_after_bytes = -1
	var live: String = str(fixture["base"]).path_join("live.new")
	var driven: Dictionary = _drive(client, client.stager.start(str(fixture["zip"]), client.manifest, live), 1)
	check(UpdateData.flag(UpdateData.dict(driven["result"])["cancelled"]), "Cancel stops the worker")
	check(not DirAccess.dir_exists_absolute(live), "no half-extracted folder after Cancel")
	check(not client.stager.is_running(), "the thread is joined after Cancel")
	check(not DirAccess.dir_exists_absolute(client.store.versions_dir()), "nothing reached versions/")
	_free(client)


func test_shutdown_joins_a_running_worker() -> void:
	var fixture: Dictionary = _big("stage-thread-exit")
	var manifest: Dictionary = fixture["manifest"]
	var client: UpdateClient = _client(str(fixture["base"]), manifest)
	var target: String = str(fixture["base"]).path_join("exit.new")
	var job: ZipImportJob = client.stager.start(str(fixture["zip"]), client.manifest, target)
	client.stager.shutdown()
	check(job.is_finished(), "shutdown() joins the worker (the runner does so when it is freed)")
	check(not client.stager.is_running(), "no thread is left")
	var result: Dictionary = client.stager.finish(job)
	check(UpdateData.flag(result["cancelled"]) or UpdateData.flag(result["ok"]), "a cancelled (or already complete) result")
	if UpdateData.flag(result["cancelled"]):
		check(not DirAccess.dir_exists_absolute(target), "no half-extracted folder")
	_free(client)

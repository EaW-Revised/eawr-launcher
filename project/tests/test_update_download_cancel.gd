extends TestCase
## Download follow-ups from the launcher#131 review (launcher#132): a busy file worker waits instead of answering "no
## match" (which could delete a good file), the bytes of a cancelled fresh download kept only as .next are resumed from
## instead of deleted, and a player Cancel during the transfer itself ends the download without the client's retries.
## Local files under user:// and a loopback server inside this test only; no real release feed is reached.

const SIZE: int = 4 * 1048576
const REFUSED_URL: String = "https://evil.example/x.zip"


## A file of random bytes; returns them.
func _random_file(path: String, size: int) -> PackedByteArray:
	var bytes: PackedByteArray = Crypto.new().generate_random_bytes(size)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()
	return bytes


func _sha(bytes: PackedByteArray) -> String:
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


## Occupies the download's file worker with the hash of a large file, as a second check would find it.
func _busy(download: UpdateDownload, base: String) -> ZipImportJob:
	var other: String = base.path_join("other.bin")
	_random_file(other, 6 * SIZE)
	var job: ZipImportJob = download.file_work.start(UpdateFileWork.hash_job.bind(other))
	check(job != null and download.file_work.is_running(), "the worker is busy")
	return job


func test_a_busy_file_worker_is_waited_for_not_read_as_no_match() -> void:
	var base: String = UpdateFixture.temp_dir("download-busy")
	var part: String = base.path_join("a.zip.part")
	var sha: String = _sha(_random_file(part, SIZE))
	var download: UpdateDownload = UpdateDownload.new()
	var busy: ZipImportJob = _busy(download, base)
	check(await download._verified(part, SIZE, sha) == UpdateDownload.Check.YES, "the good file is still a match")
	check(busy.is_finished() and not download.file_work.is_running(), "the other job ran to its end and was joined")
	# The path that used to delete: a resume header that does not fit sends _merge to its not-kept branch, which
	# removes part and .next unless one of them verifies. Busy must not count as "does not verify".
	busy = _busy(download, base)
	_random_file(part + ".next", 1000)
	var answer: Dictionary = {"ok": false, "status": 206, "headers": {"content-range": "bytes 0-999/1000"},
		"body": PackedByteArray(), "error": ""}
	answer = await download._merge(answer, part, part + ".next", SIZE, SIZE, sha)
	check(UpdateData.flag(answer["ok"]), "the complete part is accepted while the worker was busy: " + str(answer["error"]))
	check_equal(_length(part), SIZE, "the good part is not deleted")
	download.file_work.finish(busy)
	# A Cancel while it waits is a cancel (nothing removed), never "no match".
	busy = _busy(download, base)
	download.cancel()
	check(await download._verified(part, SIZE, sha) == UpdateDownload.Check.STOPPED, "a cancel while busy stops")
	check_equal(_length(part), SIZE, "the part stays after the cancel")
	download.file_work.finish(busy)
	download.free()


func test_a_cancelled_fresh_download_kept_as_next_resumes_on_the_next_try() -> void:
	var part: String = UpdateFixture.temp_dir("download-adopt").path_join("a.zip.part")
	var sha: String = "b".repeat(64)
	var arrived: PackedByteArray = _random_file(part + ".next", SIZE / 4)
	UpdateJsonFile.write(part + ".json", {"sha256": sha, "size": SIZE})
	var download: UpdateDownload = UpdateDownload.new()
	var answer: Dictionary = await download.download_archive(REFUSED_URL, part, SIZE, sha)
	check(UpdateData.flag(answer.get("refused")), "the try goes on to the (refused) request")
	check_equal(FileAccess.get_file_as_bytes(part), arrived, "the kept .next became the part it resumes from")
	check(not FileAccess.file_exists(part + ".next"), "no .next is left")
	# A .next of another archive (the sidecar names other bytes) is never resumed from.
	DirAccess.remove_absolute(part)
	_random_file(part + ".next", SIZE / 4)
	UpdateJsonFile.write(part + ".json", {"sha256": "c".repeat(64), "size": SIZE})
	answer = await download.download_archive(REFUSED_URL, part, SIZE, sha)
	check(not FileAccess.file_exists(part) and not FileAccess.file_exists(part + ".next"), "another archive's bytes are dropped")
	download.free()


func test_a_cancel_and_a_refused_rename_lose_nothing_on_windows() -> void:
	if OS.get_name() != "Windows":
		return
	var part: String = UpdateFixture.temp_dir("download-adopt-locked").path_join("a.zip.part")
	var sha: String = "b".repeat(64)
	var arrived: PackedByteArray = _random_file(part + ".next", SIZE / 2)
	UpdateJsonFile.write(part + ".json", {"sha256": sha, "size": SIZE})
	var lock: FileAccess = FileAccess.open(part + ".next", FileAccess.READ)
	var download: UpdateDownload = UpdateDownload.new()
	download.file_work.cancel_after_bytes = SIZE / 8
	var answer: Dictionary = {"ok": false, "status": 200, "headers": {}, "body": PackedByteArray(), "error": ""}
	answer = await download._merge(answer, part, part + ".next", 0, SIZE, sha)
	check(UpdateData.flag(answer.get("cancelled")), "the copy that replaces the refused rename was cancelled")
	check(not FileAccess.file_exists(part), "no half-placed part")
	lock.close()
	download.file_work.cancel_after_bytes = -1
	answer = await download.download_archive(REFUSED_URL, part, SIZE, sha)
	check_equal(FileAccess.get_file_as_bytes(part), arrived, "the next try resumes from the bytes that arrived")
	download.free()


func test_a_cancel_during_the_transfer_is_not_retried() -> void:
	var base: String = UpdateFixture.temp_dir("download-cancel-transfer")
	var server: SlowServer = SlowServer.new()
	check_equal(server.listen(), OK, "the loopback server listens")
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.process_frame.connect(server.poll)
	var download: UpdateDownload = UpdateDownload.new()
	download.allow_loopback = true
	download.timeout_seconds = 3.0
	var settings: UpdateSettings = UpdateSettings.new(base.path_join("settings.json"))
	settings.set_enabled(true)
	var client: UpdateClient = UpdateClient.new(settings, UpdateStore.new(base.path_join("updates")), download)
	client.retry_delays = [0.05, 0.05, 0.05]
	tree.root.add_child(client)
	# The player presses Cancel once the first bytes are on disk.
	download.progressed.connect(func(_fraction: float) -> void: download.cancel(), CONNECT_ONE_SHOT)
	var part: String = base.path_join("a.zip.part")
	var url: String = "http://127.0.0.1:%d/a.zip" % server.port
	var answer: Dictionary = await client._download_with_retries(url, part, SlowServer.TOTAL, "d".repeat(64))
	tree.process_frame.disconnect(server.poll)
	check(not UpdateData.flag(answer["ok"]), "the cancelled download did not succeed")
	check_equal(server.requests, 1, "one request: the Cancel ended the download, no retry followed")
	check(_length(part) > 0 and _length(part) <= SlowServer.FIRST, "what arrived before the Cancel is kept for the next try (%d bytes)" % _length(part))
	server.stop()
	client.queue_free()


## Answers every request with the head of a large archive and then holds the connection open, as a slow link would.
class SlowServer:
	const TOTAL: int = 1048576
	const FIRST: int = 65536

	var port: int = 0
	var requests: int = 0
	var _server: TCPServer = TCPServer.new()
	var _peers: Array[StreamPeerTCP] = []
	var _held: Array[StreamPeerTCP] = []

	func listen() -> Error:
		var started: Error = _server.listen(0, "127.0.0.1")
		port = _server.get_local_port()
		return started

	func poll() -> void:
		while _server.is_connection_available():
			_peers.append(_server.take_connection())
		for peer: StreamPeerTCP in _peers.duplicate():
			peer.poll()
			if peer.get_available_bytes() <= 0:
				continue
			# One answer per connection, however the request arrives.
			peer.get_data(peer.get_available_bytes())
			_peers.erase(peer)
			_held.append(peer)
			requests += 1
			var head: String = "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nContent-Type: application/octet-stream\r\n\r\n" % TOTAL
			peer.put_data(head.to_ascii_buffer())
			var body: PackedByteArray = PackedByteArray()
			body.resize(FIRST)
			peer.put_data(body)

	func stop() -> void:
		for peer: StreamPeerTCP in _peers + _held:
			peer.disconnect_from_host()
		_server.stop()

extends TestCase
## Real filesystem regression cases, including Windows deny-delete handles.

const PAYLOAD: String = "a complete verified archive"


func _write(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _answer() -> Dictionary:
	return {"ok": true, "status": 200, "headers": {}, "body": PackedByteArray(), "error": ""}


func test_windows_locked_response_is_copied_and_verified() -> void:
	var part: String = UpdateFixture.temp_dir("locked-response").path_join("a.part")
	_write(part + ".next", PAYLOAD)
	var lock: FileAccess = FileAccess.open(part + ".next", FileAccess.READ)
	var renamed: Error = DirAccess.rename_absolute(part + ".next", part)
	print("WINDOWS-RENAME-PROBE locked source Error %d (%s)" % [renamed, error_string(renamed)])
	if OS.get_name() == "Windows":
		check(renamed != OK, "a Windows open reader denies rename")
	if renamed == OK:
		lock.close()
		_write(part + ".next", PAYLOAD)
	var download: UpdateDownload = UpdateDownload.new()
	var answer: Dictionary = await download._merge(_answer(), part, part + ".next", 0, PAYLOAD.length(), PAYLOAD.sha256_text())
	check(UpdateData.flag(answer["ok"]), "complete locked response is accepted: " + str(answer["error"]))
	check_equal(FileAccess.get_file_as_string(part), PAYLOAD, "copy fallback retains exact bytes")
	lock.close()
	download.free()


func test_locked_destination_accepts_verified_response_in_place() -> void:
	var part: String = UpdateFixture.temp_dir("locked-destination").path_join("a.part")
	_write(part, "old partial")
	_write(part + ".next", PAYLOAD)
	var lock: FileAccess = FileAccess.open(part, FileAccess.READ)
	var download: UpdateDownload = UpdateDownload.new()
	var answer: Dictionary = await download._merge(_answer(), part, part + ".next", 11, PAYLOAD.length(), PAYLOAD.sha256_text())
	check(UpdateData.flag(answer["ok"]), "verified response is accepted even if destination is locked")
	var accepted: String = str(answer.get("path", part))
	check_equal(FileAccess.get_file_as_string(accepted), PAYLOAD, "accepted path contains manifest bytes")
	if OS.get_name() == "Windows":
		check_equal(accepted, part + ".next", "locked destination uses the verified response directly")
	lock.close()
	download.free()


func test_unverified_response_is_preserved_but_never_accepted_on_placement_failure() -> void:
	var part: String = UpdateFixture.temp_dir("bad-locked-response").path_join("a.part")
	_write(part, "old partial")
	_write(part + ".next", PAYLOAD)
	var lock: FileAccess = FileAccess.open(part, FileAccess.READ)
	var download: UpdateDownload = UpdateDownload.new()
	var answer: Dictionary = await download._merge(_answer(), part, part + ".next", 11, PAYLOAD.length(), "a".repeat(64))
	if OS.get_name() == "Windows":
		check(not UpdateData.flag(answer["ok"]), "wrong hash cannot bypass placement failure")
		check_contains(str(answer["error"]), "Error", "filesystem failure includes actual error codes")
		check_equal(FileAccess.get_file_as_string(part + ".next"), PAYLOAD, "failed placement preserves response")
	lock.close()
	download.free()


func test_resume_closes_both_files_before_cleanup() -> void:
	var part: String = UpdateFixture.temp_dir("append-close").path_join("a.part")
	_write(part, PAYLOAD.left(5))
	_write(part + ".next", PAYLOAD.substr(5))
	var answer: Dictionary = _answer()
	answer["status"] = 206
	answer["headers"] = {"content-range": "bytes 5-%d/%d" % [PAYLOAD.length() - 1, PAYLOAD.length()]}
	var download: UpdateDownload = UpdateDownload.new()
	answer = await download._merge(answer, part, part + ".next", 5, PAYLOAD.length(), PAYLOAD.sha256_text())
	check(UpdateData.flag(answer["ok"]), "resume accepted")
	check_equal(FileAccess.get_file_as_string(part), PAYLOAD, "resume bytes")
	check(not FileAccess.file_exists(part + ".next"), "source handle closed before deletion")
	check_equal(DirAccess.rename_absolute(part, part + ".done"), OK, "target handle closed before rename")
	download.free()


func test_complete_verified_response_survives_contradictory_range() -> void:
	var part: String = UpdateFixture.temp_dir("full-resume").path_join("a.part")
	_write(part, "old partial")
	_write(part + ".next", PAYLOAD)
	var answer: Dictionary = _answer()
	answer["status"] = 206
	answer["headers"] = {"content-range": "bytes 0-25/26"}
	var download: UpdateDownload = UpdateDownload.new()
	answer = await download._merge(answer, part, part + ".next", 11, PAYLOAD.length(), PAYLOAD.sha256_text())
	check(UpdateData.flag(answer["ok"]), "manifest hash proves a complete response despite the range")
	check_equal(str(answer.get("path", "")), part + ".next", "verified bytes survive")
	download.free()

extends Node
## Drives the real updater client against tools/fake_release_server.py (a local fake of the release feed).
## Started by tools/run_tests.py, never by the unit-test runner. Prints one line:
##   INTEGRATION-RESULT {json}
## User arguments: --server=<http://127.0.0.1:port> --flow=<full|twice|disabled> --channel=<stable|preview>

var _result: Dictionary = {}


func _ready() -> void:
	var server: String = ""
	var flow: String = "full"
	var channel: String = "stable"
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--server="):
			server = argument.trim_prefix("--server=")
		elif argument.begins_with("--flow="):
			flow = argument.trim_prefix("--flow=")
		elif argument.begins_with("--channel="):
			channel = argument.trim_prefix("--channel=")
	await _run(server, flow, channel)
	print("INTEGRATION-RESULT " + JSON.stringify(_result))
	get_tree().quit(0)


## A part file must survive a connection that cannot be made, and a refused address must not be retried.
func _unreachable(download: UpdateDownload, store: UpdateStore) -> void:
	DirAccess.make_dir_recursive_absolute(store.staging_dir())
	var part: String = store.staging_dir().path_join("x.zip.part")
	var file: FileAccess = FileAccess.open(part, FileAccess.WRITE)
	file.store_string("0123456789")
	file.close()
	var sha: String = "a".repeat(64)
	UpdateJsonFile.write(part + ".json", {"sha256": sha, "size": 100})
	_result["unreachable"] = await download.download_archive("http://127.0.0.1:1/x.zip", part, 100, sha)
	_result["refused"] = await download.download_archive("https://evil.example/x.zip", part, 100, sha)
	_result["part_size"] = FileAccess.open(part, FileAccess.READ).get_length() if FileAccess.file_exists(part) else -1


func _run(server: String, flow: String, channel: String) -> void:
	var work: String = UpdateFixture.temp_dir("integration-" + flow)
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	settings.set_enabled(flow != "disabled")
	settings.set_channel(channel)
	var store: UpdateStore = UpdateStore.new(work.path_join("updates"))
	var download: UpdateDownload = UpdateDownload.new()
	download.allow_loopback = true
	download.timeout_seconds = 10.0
	add_child(download)
	var client: UpdateClient = UpdateClient.new(settings, store, download)
	client.listing_url = server + "/repos/EaW-Revised/EaW-Revised/releases?per_page=30"
	client.installed_version = "0.3.1"
	client.retry_delays = [0.05, 0.05, 0.05]
	add_child(client)
	if flow == "stale":
		# A crash between the rename and the marker left an unverified folder of the version we are about to stage.
		DirAccess.make_dir_recursive_absolute(store.version_dir("0.3.2"))
		var leftover: FileAccess = FileAccess.open(store.version_dir("0.3.2").path_join("junk.txt"), FileAccess.WRITE)
		leftover.store_string("left over")
		leftover.close()
	if flow == "unreachable":
		await _unreachable(download, store)
		return
	_result["check"] = await client.check(true)
	if UpdateData.flag(UpdateData.dict(_result["check"]).get("update")):
		if flow in ["recover_part", "recover_next"]:
			DirAccess.make_dir_recursive_absolute(store.staging_dir())
			var archive: Dictionary = client.manifest["archive"]
			var part: String = store.staging_dir().path_join(str(archive["name"]) + ".part")
			# Simulate a complete response left by a failed placement, with no valid sidecar.
			var archive_url: String = str(UpdateData.dict(client.candidate["assets"])[str(archive["name"])])
			var response: Dictionary = await download.get_bytes(archive_url, PackedStringArray(), UpdateData.integer(archive["size"]))
			var file: FileAccess = FileAccess.open(part + (".next" if flow == "recover_next" else ""), FileAccess.WRITE)
			file.store_buffer(UpdateData.bytes(response["body"]))
			file.close()
		_result["fetch"] = await client.fetch_and_stage()
		if UpdateData.flag(UpdateData.dict(_result["fetch"]).get("ok")):
			_result["activate"] = client.activate()
	if flow == "twice":
		_result["check2"] = await client.check(true)
	_result["versions"] = Array(store.installed_versions())
	_result["current"] = store.resolve()
	_result["staging"] = Array(DirAccess.get_files_at(store.staging_dir()))
	_result["state"] = store.read_state()

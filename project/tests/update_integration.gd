extends Node
## Drives the real updater client against tools/fake_release_server.py (a local fake of the release feed).
## Started by tools/run_tests.py, never by the unit-test runner. Prints one line:
##   INTEGRATION-RESULT {json}
## User arguments: --server=<http://127.0.0.1:port> --flow=<full|twice|disabled> --channel=<stable|preview>

## The dummy credentials of the private-channel scenarios (tools/fake_release_server.py holds the same token).
## No real token exists anywhere in this repository.
const DUMMY_TOKEN: String = "dummy_test_token_0123456789abcdef"
const DUMMY_REPO: String = "example-owner/example-private-repo"

var _result: Dictionary = {}


func _ready() -> void:
	var problem: String = TestCase.sandbox_problem()
	if not problem.is_empty():
		print("TEST-SANDBOX refused: " + problem)
		get_tree().quit(3)
		return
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
	if not flow.begins_with("auto") and not flow.begins_with("panel"):
		settings.set_enabled(flow != "disabled")
	if flow == "panel_opt_out":
		settings.set_enabled(false)
	if flow == "panel_no_start" or flow == "panel_manual":
		settings.set_check_on_start(false)
	settings.set_channel(channel)
	var private_flow: bool = flow.begins_with("private")
	if private_flow and flow != "private_no_token":
		settings.set_private_access(DUMMY_REPO, DUMMY_TOKEN)
	if private_flow:
		settings.set_channel("private")
	var store: UpdateStore = UpdateStore.new(work.path_join("updates"))
	var download: UpdateDownload = UpdateDownload.new()
	download.allow_loopback = true
	download.timeout_seconds = 10.0
	add_child(download)
	var client: UpdateClient = UpdateClient.new(settings, store, download)
	client.listing_url = server + "/repos/EaW-Revised/EaW-Revised/releases?per_page=30"
	client.installed_version = "0.3.1"
	client.retry_delays = [0.05, 0.05, 0.05]
	if flow == "cancel_stage":
		# The worker thread cancels itself after the first bytes it reads, as a Cancel during "Verifying files..." would.
		client.stager.cancel_after_bytes = 1
	if private_flow:
		client.private_listing_override = server + "/repos/" + DUMMY_REPO + "/releases?per_page=30"
		client.listing_url = server + "/repos/EaW-Revised/EaW-Revised/releases?per_page=30"
		await _private(client, store, work, flow)
		return
	if flow.ends_with("offline"):
		client.listing_url = "http://127.0.0.1:1/offline"
	if flow.begins_with("panel"):
		await _panel_startup(client, flow)
		_result["versions"] = Array(store.installed_versions())
		_result["current"] = store.resolve()
		return
	add_child(client)
	if flow in ["bounded_backoff", "legacy_backoff"]:
		var stamp: int = int(Time.get_unix_time_from_system())
		if flow == "legacy_backoff":
			UpdateJsonFile.write(work.path_join("settings.json"), {"updates": {"retry_until": stamp + 3153600000}})
		_result["check"] = await client.check(false, stamp)
		client.settings = UpdateSettings.new(work.path_join("settings.json"))
		_result["delay"] = client.settings.retry_until() - stamp
		_result["during"] = await client.check(true, stamp + 3599)
		_result["after"] = await client.check(true, stamp + 3601)
		_result["versions"] = Array(store.installed_versions())
		_result["current"] = store.resolve()
		return
	if flow.begins_with("auto"):
		var messages: Array[String] = []
		client.status_changed.connect(func(text: String) -> void: messages.append(text))
		_result["check"] = await client.check(false)
		_result["messages"] = messages.duplicate()
		_result["retry_until"] = settings.retry_until()
		_result["check2"] = await client.check(false)
		if flow in ["auto_twice", "auto_rate"]:
			_result["check3"] = await client.check(true)
		_result["versions"] = Array(store.installed_versions())
		_result["current"] = store.resolve()
		return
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
	if flow == "twice":
		_result["etag_first"] = settings.etag()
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
		if flow == "cancel_transfer":
			# The player presses Cancel once the first bytes of the archive are on disk (launcher#132).
			download.progressed.connect(func(_fraction: float) -> void: download.cancel(), CONNECT_ONE_SHOT)
		_result["fetch"] = await client.fetch_and_stage()
		if UpdateData.flag(UpdateData.dict(_result["fetch"]).get("ok")):
			_result["activate"] = client.activate()
	if flow == "twice":
		# Activation selects the next launch; simulate restarting into that selected version.
		if UpdateData.flag(UpdateData.dict(_result.get("activate")).get("ok")):
			client.installed_version = str(store.resolve().get("version", ""))
		_result["check2"] = await client.check(true)
	_result["versions"] = Array(store.installed_versions())
	_result["current"] = store.resolve()
	_result["staging"] = Array(DirAccess.get_files_at(store.staging_dir()))
	_result["version_dirs"] = Array(DirAccess.get_directories_at(store.versions_dir()))
	_result["state"] = store.read_state()
	_result["channel"] = settings.channel()


## One private-channel scenario. Besides what the client reports it records every status line and scans the whole
## updater folder for the dummy token: it may live in settings.json and nowhere else.
func _private(client: UpdateClient, store: UpdateStore, work: String, flow: String) -> void:
	if flow == "private_panel_leave":
		await _panel_leave(client)
		return
	if flow.begins_with("private_panel_"):
		await _panel_kit(client, flow)
		return
	add_child(client)
	var messages: Array[String] = []
	client.status_changed.connect(func(text: String) -> void: messages.append(text))
	_result["check"] = await client.check(true)
	_result["kits"] = client.kits.map(func(kit: Dictionary) -> String: return str(kit["tag"]))
	_result["channel"] = client.settings.channel()
	if UpdateData.flag(UpdateData.dict(_result["check"]).get("update")):
		if flow == "private_older":
			_result["gate"] = await client.fetch_and_stage()
			_result["leave_before"] = client.leave_reason()
		var confirmed: bool = flow == "private_older"
		_result["fetch"] = await client.fetch_and_stage(confirmed)
		if UpdateData.flag(UpdateData.dict(_result["fetch"]).get("ok")):
			_result["activate"] = client.activate()
	_result["leave_after"] = client.leave_reason()
	_result["on_kit"] = client.on_kit()
	_result["messages"] = messages
	_result["leaks"] = _files_with_token(work)
	_result["settings_has_token"] = FileAccess.get_file_as_string(work.path_join("settings.json")).contains(DUMMY_TOKEN)
	_result["versions"] = Array(store.installed_versions())
	_result["current"] = store.resolve()
	_result["staging"] = Array(DirAccess.get_files_at(store.staging_dir()))


## The panel while a kit is in use: leaving Private asks first, a no keeps Private, a yes leaves it.
func _panel_leave(client: UpdateClient) -> void:
	var panel: UpdatesPanel = UpdatesPanel.new(client)
	add_child(panel)
	client.running_folder = "kit-0.3.3-kit.2"
	panel._refresh()
	_result["private_enabled"] = not panel._channel.is_item_disabled(2)
	_result["selected_before"] = panel._channel.selected
	panel._on_channel(0)
	await get_tree().process_frame
	_result["asked"] = panel._confirm.visible
	_result["channel_while_asking"] = client.settings.channel()
	panel._confirm.canceled.emit()
	_result["channel_after_no"] = client.settings.channel()
	_result["selected_after_no"] = panel._channel.selected
	panel._on_channel(0)
	await get_tree().process_frame
	panel._confirm.confirmed.emit()
	_result["channel_after_yes"] = client.settings.channel()
	client.running_folder = ""
	panel._on_channel(2)
	while panel._busy:
		await get_tree().process_frame
	_result["channel_without_kit"] = client.settings.channel()
	panel._confirm.hide()
	panel._on_channel(0)
	_result["asked_without_kit"] = panel._confirm.visible
	_result["channel_left_freely"] = client.settings.channel()
	_result["versions"] = Array(client.store.installed_versions())
	_result["current"] = client.store.resolve()


## The kit buttons of the panel, pressed the way a player does. `private_panel_kit`: Download, then Install.
## `private_panel_older`: the kit is older than the installed version, so Download asks first; a no does nothing
## and says so, a yes downloads.
func _panel_kit(client: UpdateClient, flow: String) -> void:
	var panel: UpdatesPanel = UpdatesPanel.new(client)
	add_child(panel)
	var restarts: Array[String] = []
	panel.restart_requested.connect(func(version: String) -> void: restarts.append(version))
	panel.check_now()
	await _settled(panel)
	_result["offered"] = not client.manifest.is_empty()
	_result["fetch_before"] = panel._fetch.visible
	_result["install_before"] = panel._install.visible
	if flow == "private_panel_older":
		panel._on_fetch()
		await _settled(panel)
		_result["asked"] = panel._confirm.visible
		_result["ask_text"] = panel._confirm.dialog_text
		panel._confirm.canceled.emit()
		_result["status_after_no"] = panel._status.text
		_result["fetch_after_no"] = panel._fetch.visible
		_result["install_after_no"] = panel._install.visible
		_result["versions_after_no"] = Array(client.store.installed_versions())
		_result["staging_after_no"] = Array(DirAccess.get_files_at(client.store.staging_dir()))
		panel._on_fetch()
		await _settled(panel)
		panel._confirm.confirmed.emit()
	else:
		panel._on_fetch()
	await _settled(panel)
	_result["fetch_after"] = panel._fetch.visible
	_result["install_after"] = panel._install.visible
	_result["status_after"] = panel._status.text
	panel._on_install()
	_result["restarts"] = restarts
	_result["leaks"] = _files_with_token(client.store.root.get_base_dir())
	_result["versions"] = Array(client.store.installed_versions())
	_result["current"] = client.store.resolve()


## Waits until the panel is not busy (a few frames first, so a press that only asks has shown its question).
func _settled(panel: UpdatesPanel) -> void:
	var started: int = Time.get_ticks_msec()
	await get_tree().process_frame
	while panel._busy and Time.get_ticks_msec() - started < 15000:
		await get_tree().process_frame


## Files under `folder` (other than the settings file) that contain the dummy token.
func _files_with_token(folder: String) -> Array[String]:
	var found: Array[String] = []
	for name: String in DirAccess.get_files_at(folder):
		if name.begins_with("settings.json"):
			continue
		if FileAccess.get_file_as_string(folder.path_join(name)).contains(DUMMY_TOKEN):
			found.append(name)
	for name: String in DirAccess.get_directories_at(folder):
		for inner: String in _files_with_token(folder.path_join(name)):
			found.append(name + "/" + inner)
	return found


func _panel_startup(client: UpdateClient, flow: String) -> void:
	var panel: UpdatesPanel = UpdatesPanel.new(client)
	add_child(panel)
	var started: int = Time.get_ticks_msec()
	var restarts: Array[String] = []
	panel.restart_requested.connect(func(version: String) -> void: restarts.append(version))
	panel.set_installed("0.3.1", "")
	panel.set_installed("0.3.1", "")
	if flow == "panel_manual":
		panel.check_now()
	_result["responsive"] = not panel._switch.disabled
	if flow == "panel_cancel":
		await get_tree().create_timer(0.1).timeout
		panel._on_switch(false)
	var frames: int = 0
	while panel._busy and Time.get_ticks_msec() - started < 8000:
		frames += 1
		await get_tree().process_frame
	_result["elapsed_ms"] = Time.get_ticks_msec() - started
	_result["frames"] = frames
	_result["status"] = panel._status.text
	_result["busy"] = panel._busy
	_result["deadline"] = client.download.deadline_msec
	_result["notice"] = panel._startup_notice.text
	_result["notes"] = panel._notes.text
	_result["download_offered"] = panel._fetch.visible
	_result["enabled"] = client.settings.enabled()
	_result["flow"] = flow
	_result["prompt_visible"] = panel._confirm.visible
	_result["prompt_text"] = panel._confirm.dialog_text
	if flow == "panel_prompt_no":
		panel._confirm.canceled.emit()
		panel._confirm.hide()
		_result["dismissed"] = client.settings.dismissed_version()
		client.settings.record_check(0, "")
		panel._run_check(false)
		while panel._busy and Time.get_ticks_msec() - started < 16000:
			await get_tree().process_frame
		_result["prompt_again"] = panel._confirm.visible
	if flow == "panel_prompt_yes":
		panel._confirm.confirmed.emit()
		while restarts.is_empty() and Time.get_ticks_msec() - started < 16000:
			await get_tree().process_frame
		_result["restarts"] = restarts

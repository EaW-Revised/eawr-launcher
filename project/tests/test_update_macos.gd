extends TestCase
## macOS: the launcher finds a release that has a Mac app and opens its page. It downloads and replaces nothing.

const MAC_ASSET: String = "update-manifest-macos.json"
const PAGE: String = "https://github.com/EaW-Revised/EaW-Revised/releases/tag/"


class FakeDownload:
	extends UpdateDownload
	## Answers the release list and each release's Mac manifest; counts archive downloads.
	var listing: String = "[]"
	var asked: PackedStringArray = []
	var archives: int = 0

	static func zip(tag: String) -> String:
		return "eaw-revised-%s-macos-arm64.zip" % tag

	static func manifest(tag: String) -> Dictionary:
		return {"schema": 1, "project": "eaw-revised", "tag": tag, "version": tag.trim_prefix("v"),
			"channel": "preview" if tag.contains("-") else "stable", "build_id": "a".repeat(40), "min_updater": 1,
			"platform": "macos-arm64", "signature": "", "notes": "", "archive": {"name": zip(tag), "size": 7, "sha256": "b".repeat(64)}}

	func get_bytes(url: String, _headers: PackedStringArray, _max_bytes: int, _token: String = "") -> Dictionary:
		asked.append(url)
		var body: String = listing
		if url.ends_with(MAC_ASSET):
			body = JSON.stringify(manifest(url.get_base_dir().get_file()))
		return {"ok": true, "status": 200, "headers": {}, "body": body.to_utf8_buffer(), "error": ""}

	func download_archive(_url: String, _part: String, _size: int, _sha256: String, _token: String = "",
			_accept: String = "") -> Dictionary:
		archives += 1
		return {"ok": false, "status": 0, "headers": {}, "error": "not on a Mac", "refused": true}


static func _release(tag: String, assets: PackedStringArray) -> Dictionary:
	var list: Array[Dictionary] = []
	for name: String in assets:
		list.append({"name": name, "browser_download_url": "https://github.com/EaW-Revised/EaW-Revised/releases/download/%s/%s" % [tag, name]})
	return {"tag_name": tag, "draft": false, "prerelease": tag.contains("-"), "body": "notes for " + tag, "assets": list}


static func _listing() -> String:
	return JSON.stringify([_release("v0.3.18", ["update-manifest.json", "update-manifest-linux.json"]),
		_release("v0.3.17", ["update-manifest.json", MAC_ASSET, FakeDownload.zip("v0.3.17")]),
		_release("v0.3.16", ["update-manifest.json"])])


func test_a_release_without_a_mac_app_is_no_update() -> void:
	var mac: Dictionary = UpdateFeed.choose(_listing(), "stable", "0.3.16", "", false, false, "macOS")
	check_equal(str(UpdateData.dict(mac["candidate"]).get("version")), "0.3.17", "the newest release that has a Mac app")
	check(str(UpdateData.dict(mac["candidate"]).get("manifest_url")).ends_with("/v0.3.17/" + MAC_ASSET), "and its own manifest")
	var current: Dictionary = UpdateFeed.choose(_listing(), "stable", "0.3.17", "", false, false, "macOS")
	check(UpdateData.flag(current["ok"]) and not UpdateData.flag(current["update"]), "a newer release for other systems is no update and no error")
	var windows: Dictionary = UpdateFeed.choose(_listing(), "stable", "0.3.16", "", false, false, "Windows")
	check_equal(str(UpdateData.dict(windows["candidate"]).get("version")), "0.3.18", "Windows still takes the newest")
	var linux: Dictionary = UpdateFeed.choose(JSON.stringify([_release("v0.3.18", ["update-manifest.json"])]), "stable", "0.3.16", "", false, false, "Linux")
	check(not UpdateData.flag(linux["ok"]), "Linux still reports a release without its manifest")


func test_mac_manifest_is_read_strictly() -> void:
	var good: Dictionary = UpdateManifest.parse_image(JSON.stringify(FakeDownload.manifest("v0.3.17")), "v0.3.17", "stable", "macos-arm64", ".zip")
	check(UpdateData.flag(good["ok"]), "valid: " + str(good["error"]))
	check(not UpdateData.flag(UpdateManifest.parse_image(JSON.stringify(FakeDownload.manifest("v0.3.17")))["ok"]), "Linux refuses it")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(FakeDownload.manifest("v0.3.17")))["ok"]), "Windows refuses it")
	for row: Array in [["platform", "linux-x64"], ["tag", "v0.3.18"], ["signature", "x"], ["files", []]]:
		var data: Dictionary = FakeDownload.manifest("v0.3.17")
		data[str(row[0])] = row[1]
		check(not UpdateData.flag(UpdateManifest.parse_image(JSON.stringify(data), "v0.3.17", "stable", "macos-arm64", ".zip")["ok"]), "refused: " + str(row[0]))


func test_state_stays_out_of_the_app() -> void:
	var client: UpdateClient = UpdateHome.client("/Applications/EAWR.app/Contents/Resources", "macOS", "")
	check_equal(client.store.root, UpdateHome.shared_root(), "in the user data folder")
	check(client.opens_page, "updates open a page")
	check_equal(client.blocker, "", "and are looked for")
	check_equal(client.legacy_root, "", "nothing old is removed")
	client.download.free()
	client.free()
	var windows: UpdateClient = UpdateHome.client(UpdateFixture.temp_dir("mac-not-windows"), "Windows", "")
	check(not windows.opens_page, "Windows installs its updates")
	windows.download.free()
	windows.free()


func test_update_opens_the_page_and_downloads_nothing() -> void:
	var work: String = UpdateFixture.temp_dir("mac-page")
	var download: FakeDownload = FakeDownload.new()
	download.listing = _listing()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work.path_join("updates")), download)
	client.opens_page = true
	client.installed_version = "0.3.16"
	var panel: UpdatesPanel = UpdatesPanel.new(client)
	var opened: PackedStringArray = []
	panel.shell_open = func(url: String) -> Error:
		opened.append(url)
		return OK
	var tree: SceneTree = Engine.get_main_loop()
	await tree.process_frame  # the runner's own scene may still be setting up
	tree.root.add_child(panel)
	var strip: UpdateStrip = UpdateStrip.new()
	tree.root.add_child(strip)
	strip.bind(panel)
	await panel.check_and_wait()
	check_equal(panel.failure, "", "the check works")
	check_equal(str(client.candidate.get("version", "")), "0.3.17", "found")
	check_equal(opened.size(), 0, "a check opens nothing")
	var button: Button = strip.find_child("UpdateButton", true, false)
	check(button != null and button.visible and button.text == UpdatePageFlow.OPEN, "the strip offers the page")
	var state: Dictionary = UpdateStripSnapshot.strip(panel)
	check_equal(str(state["text"]), "Update available: 0.3.17" + UpdatePageFlow.NOTE, "and says what to do")
	check_contains(UpdatePageFlow.question(client, "0.3.17"), "Open the download page?", "the startup question")
	button.pressed.emit()
	check_equal(opened, PackedStringArray([PAGE + "v0.3.17"]), "the release's own page")
	check_equal(panel.failure, "", "opening it is no failure")
	check_equal(panel.phase, "idle", "and nothing is in progress")
	check_equal(download.archives, 0, "nothing was downloaded")
	check(not DirAccess.dir_exists_absolute(client.store.versions_dir()), "nothing was staged")
	check(not client.store.read_state().has("highest"), "and the version is not counted as installed")
	tree.root.remove_child(strip)
	strip.free()
	tree.root.remove_child(panel)
	panel.free()

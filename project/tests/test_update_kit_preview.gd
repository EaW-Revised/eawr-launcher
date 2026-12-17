extends "res://tests/downgrade_case.gd"
## launcher#226: a private test kit reports the plain game version (0.3.15), which ranks above every 0.3.15-preview.N,
## so choosing Preview answered "You have the latest version."

const KIT_BUILD: String = "0.3.15-kit.4+7f942a3bc15dba34f5f8b96ee19ed63da8a4e388+gcsync2"
const NEWEST_PREVIEW: String = "0.3.15-preview.4"


## A kit folder as unzipped (no saved channel, nothing selected in its updates/), with the public list of 12-17, after
## the player picked Preview.
func _kit_client(name: String, installed: String = "0.3.15", build: String = KIT_BUILD,
		newest: String = NEWEST_PREVIEW) -> UpdateClient:
	var work: String = UpdateFixture.temp_dir(name)
	var folder: String = _player_folder(work.path_join("kit"))
	var client: UpdateClient = _unpicked(work, folder.path_join("updates"), folder, installed, build, newest)
	UpdateDowngrade.choose_channel(client, "preview")
	return client


func _unpicked(work: String, store_root: String, running: String, installed: String, build: String,
		newest: String) -> UpdateClient:
	var client: UpdateClient = _client(work, store_root, running, installed)
	var state: Dictionary = client.store.read_state()
	state.erase("channel")
	state["kit_release"] = installed
	client.store.write_state(state)
	var download: ReleaseDownload = client.download as ReleaseDownload
	download.listing = JSON.stringify([_release("v" + newest, true), _release("v" + STABLE)])
	download.manifest = JSON.stringify(UpdateFixture.manifest(UpdateFixture.files(), work.path_join("fixture.zip"),
		newest, "preview"))
	client.set("engine_build", build)  # what the service's hello says
	return client


func _folder_of(client: UpdateClient) -> String:
	return client.player_root


func _work_of(client: UpdateClient) -> String:
	return client.player_root.get_base_dir()


func _panel(client: UpdateClient, index: int) -> UpdatesPanel:
	var panel: UpdatesPanel = UpdatesPanel.new(client)
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	await tree.process_frame
	tree.root.add_child(panel)
	await panel._on_channel(index)
	await _frames()
	return panel


func _frames() -> void:
	for frame: int in 10:
		await (Engine.get_main_loop() as SceneTree).process_frame


func _answer(panel: UpdatesPanel, yes: bool) -> void:
	var dialog: ConfirmationDialog = panel.get("_confirm")
	dialog.hide()
	if yes:
		dialog.confirmed.emit()
	else:
		dialog.canceled.emit()
	await _frames()


func _close(panel: UpdatesPanel) -> void:
	(Engine.get_main_loop() as SceneTree).root.remove_child(panel)
	panel.remove_child(panel.client)
	panel.free()


func test_a_private_kit_choosing_preview_is_offered_the_newest_public_preview() -> void:
	var client: UpdateClient = _kit_client("kit-preview")
	var result: Dictionary = await client.check(true)
	check(UpdateData.flag(result.get("update")), "offered: %s" % str(result.get("error", "")))
	check_equal(str(client.candidate.get("version", "")), NEWEST_PREVIEW, "the newest public preview")
	check_contains(client.confirm_reason(), "saves made in the kit may not load", "the warning")
	check_contains(client.confirm_reason(), "kept, not deleted", "saves are kept")


## The control: the same list and channel, only the installed build differs.
func test_only_a_kit_goes_back_in_version_numbers() -> void:
	var older: UpdateClient = _kit_client("kit-preview-older", PREVIEW, PREVIEW + "+abc")
	check(UpdateData.flag((await older.check(true)).get("update")), "an earlier preview is offered it")
	check_equal(older.confirm_reason(), "", "as an ordinary update")
	var stable: UpdateClient = _kit_client("kit-preview-stable", "0.3.15", "0.3.15+abc")
	check(not UpdateData.flag((await stable.check(true)).get("update")), "the released 0.3.15 is rightly not")


func test_the_kit_build_is_read_from_the_service() -> void:
	var cases: Array = [
		["0.3.15-kit.4+abc", "0.3.15", true], ["0.3.14g+abc", "0.3.14", true], ["0.3.14.2-kit.1+abc", "0.3.14.2", true],
		["0.3.15+abc", "0.3.15", false], ["0.3.15-preview.4+abc", "0.3.15-preview.4", false],
		["0.3.15-preview.4+abc", "0.3.15", false], ["0.3.15-rc1+abc", "0.3.15", false],
		["0.3.14.2+abc", "0.3.14.2", false], ["0.3.14.2+abc", "0.3.14", false], ["0.0.0+transcript", "0.0.0", false],
		["synthetic", "0.3.15", false], ["", "0.3.15", false],
	]
	for case: Array in cases:
		check_equal(UpdateRules.is_kit_build(str(case[0]), str(case[1])), case[2], "%s as %s" % [case[0], case[1]])


func test_yes_switches_and_the_kit_folder_stays_on_the_preview() -> void:
	var client: UpdateClient = _kit_client("kit-switch")
	var work: String = _work_of(client)
	var folder: String = _folder_of(client)
	var shared: UpdateStore = _shared(work)
	_write(work.path_join("save.dat"), "kit save")
	_install(shared, NEWEST_PREVIEW)
	await client.check(true)
	var asked: Dictionary = await client.fetch_and_stage(false)
	check(asked.get("confirm") != null, "asks first")
	check(shared.read_pointer("current.json").is_empty(), "nothing selected before the yes")
	check_equal(client.settings.followed_channel(), "stable", "nothing saved before the yes")
	check(UpdateData.flag((await client.fetch_and_stage(true))["ok"]), "staged")
	var done: Dictionary = client.activate(true)
	check(UpdateData.flag(done["ok"]), "activated: %s" % str(done.get("error", "")))
	check_equal(str(shared.read_pointer("current.json")["version"]), NEWEST_PREVIEW, "selected in the shared store")
	check(not client.store.read_state().has("channel"), "the kit saved no channel")
	check_contains(_project(folder), "handover_stub.tscn", "the folder starts through the hand-over")
	var stub: Node = _stub(work, folder)
	check_equal(stub.call("_target_version"), NEWEST_PREVIEW, "every start of the kit folder ends in the preview")
	check_equal([stub.call("_may_try", NEWEST_PREVIEW), stub.call("_may_try", NEWEST_PREVIEW),
		stub.call("_may_try", NEWEST_PREVIEW)], [true, true, false], "one that never comes up cannot trap the player")
	stub.free()
	var there: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	there.kit = shared
	there.note_release(NEWEST_PREVIEW, false)
	check_equal(there.channel(), "preview", "the preview reads Preview")
	check_equal(FileAccess.get_file_as_string(work.path_join("save.dat")), "kit save", "saves untouched")
	check_equal(UpdateLegacy.run(shared.root, work.path_join("newer/updates"), work.path_join("newer"), "0.3.15")
		.get("kept"), "chosen stable", "a newer kit does not clear the store away")


func test_choosing_preview_asks_at_once_and_a_no_changes_nothing() -> void:
	var work: String = UpdateFixture.temp_dir("kit-no")
	var folder: String = _player_folder(work.path_join("kit"))
	var client: UpdateClient = _unpicked(work, folder.path_join("updates"), folder, "0.3.15", KIT_BUILD, NEWEST_PREVIEW)
	_install(_shared(work), NEWEST_PREVIEW)
	var panel: UpdatesPanel = await _panel(client, 1)
	var dialog: ConfirmationDialog = panel.get("_confirm")
	check(dialog.visible, "the question is open")
	check_contains(dialog.dialog_text, "Leave your private test kit for public version %s?" % NEWEST_PREVIEW, "what")
	await _answer(panel, false)
	check(_shared(work).read_pointer("current.json").is_empty(), "no: nothing installed")
	check_equal(_project(folder), PROJECT, "no: nothing changed")
	check_equal(client.settings.followed_channel(), "stable", "no: no channel saved")
	check_equal(client.settings.channel(), "preview", "the choice shows")
	var status: Label = panel.get("_status")
	check_contains(status.text, "Staying on the test kit", "said so")
	var strip: Dictionary = UpdateStripSnapshot.strip(panel)
	check_equal(strip["actions"], ["update", "notes"], "the offer stays in the strip")
	check(not UpdateNotice.spacing_skips(client.settings, "0.3.15", false, int(Time.get_unix_time_from_system()),
		client.on_kit()), "and the next start looks again")
	panel.update_now()
	await _frames()
	await _answer(panel, true)
	check_equal(str(_shared(work).read_pointer("current.json").get("version", "")), NEWEST_PREVIEW, "yes: selected")
	_close(panel)
	_clients.erase(client)


func test_from_the_private_channel_the_kit_keeps_it_until_the_preview_runs() -> void:
	var work: String = UpdateFixture.temp_dir("kit-private")
	var folder: String = _player_folder(work.path_join("first"))
	var kit: UpdateStore = UpdateStore.new(folder.path_join("updates"))
	_install(kit, "kit-0.3.15-kit.4")
	kit.activate("kit-0.3.15-kit.4", "b")
	kit.confirm("kit-0.3.15-kit.4")
	var client: UpdateClient = _unpicked(work, kit.root, kit.version_dir("kit-0.3.15-kit.4"), "0.3.15", KIT_BUILD,
		NEWEST_PREVIEW)
	check(client.settings.set_private_access("owner/name", "t".repeat(30)), "access saved")
	check(client.settings.set_channel("private"), "private chosen")
	_install(_shared(work), NEWEST_PREVIEW)
	var panel: UpdatesPanel = await _panel(client, 1)
	var dialog: ConfirmationDialog = panel.get("_confirm")
	check_contains(dialog.dialog_text, "Leave the private channel?", "leaving asks first")
	await _answer(panel, true)
	check_contains(dialog.dialog_text, "Leave your private test kit", "then the switch asks")
	await _answer(panel, false)
	check_equal(client.settings.followed_channel(), "private", "no: the kit is still on Private")
	await panel._on_channel(2)
	await _frames()
	check_equal(client.settings.channel(), "private", "and can be chosen again")
	await panel._on_channel(1)
	await _frames()
	await _answer(panel, true)
	await _answer(panel, true)
	check_equal(str(_shared(work).read_pointer("current.json").get("version", "")), NEWEST_PREVIEW, "switched")
	check_equal(client.settings.followed_channel(), "private", "the kit's own channel is untouched")
	check_equal(str(kit.read_pointer("current.json")["version"]), "kit-0.3.15-kit.4", "and the kit stays installed")
	check_contains(_project(folder), "handover_stub.tscn", "the folder is pointed at the preview")
	_close(panel)
	_clients.erase(client)


class PrivateDownload:
	extends ReleaseDownload
	var kits: String = ""

	func get_bytes(url: String, headers: PackedStringArray, max_bytes: int, token: String = "") -> Dictionary:
		if url.ends_with("/releases?per_page=30") and url.contains("/owner/name/"):
			return {"ok": true, "status": 200, "headers": {}, "body": kits.to_utf8_buffer(), "error": ""}
		return super(url, headers, max_bytes, token)


func test_back_to_private_from_the_preview() -> void:
	var client: UpdateClient = _kit_client("kit-back")
	var work: String = _work_of(client)
	var folder: String = _folder_of(client)
	var shared: UpdateStore = _shared(work)
	_install(shared, NEWEST_PREVIEW)
	await client.check(true)
	client.activate(true)
	shared.confirm(NEWEST_PREVIEW)
	var preview: UpdateClient = _client(work, shared.root, shared.version_dir(NEWEST_PREVIEW), NEWEST_PREVIEW)
	preview.engine_build = NEWEST_PREVIEW + "+abc"
	preview.settings.set_private_access("owner/name", "t".repeat(30))
	preview.settings.set_channel("private")
	var download: PrivateDownload = PrivateDownload.new()
	var tag: String = "kit-0.3.15-kit.5"
	var base: String = "https://api.github.com/repos/owner/name/releases/assets"
	download.kits = JSON.stringify([{"tag_name": tag, "draft": false, "prerelease": false, "published_at": "x",
		"body": "", "assets": [{"name": "update-manifest.json", "url": base + "/1"},
		{"name": "update-manifest-linux.json", "url": base + "/3"}, {"name": UpdateFixture.ARCHIVE, "url": base + "/2"}]}])
	var manifest: Dictionary = UpdateFixture.manifest(UpdateFixture.files(), work.path_join("fixture.zip"),
		"0.3.15-kit.5", "private")
	manifest["tag"] = tag
	download.manifest = JSON.stringify(manifest)
	preview.remove_child(preview.download)
	preview.download.free()
	preview.download = download
	preview.add_child(download)
	_install(shared, tag)
	var result: Dictionary = await preview.check(true)
	check(UpdateData.flag(result.get("update")), "the kit is offered: %s" % str(result.get("error", "")))
	check(UpdateData.flag((await preview.fetch_and_stage(true))["ok"]), "staged")
	check(UpdateData.flag(preview.activate(true)["ok"]), "activated")
	var stub: Node = _stub(work, folder)
	check_equal(stub.call("_target_version"), tag, "the kit folder follows back to the kit")
	stub.free()


func test_a_higher_numbered_preview_takes_the_same_way() -> void:
	var client: UpdateClient = _kit_client("kit-higher", "0.3.15", KIT_BUILD, "0.3.16-preview.1")
	var work: String = _work_of(client)
	_install(_shared(work), "0.3.16-preview.1")
	await client.check(true)
	check_contains(client.confirm_reason(), "leaves the private channel", "asks as a public build over a kit does")
	check(UpdateData.flag(client.activate(true)["ok"]), "activated")
	var stub: Node = _stub(work, _folder_of(client))
	check_equal(stub.call("_target_version"), "0.3.16-preview.1", "and sticks, with no channel saved in the kit")
	stub.free()


func test_a_stable_taken_on_preview_keeps_preview() -> void:
	var work: String = UpdateFixture.temp_dir("kit-stable")
	var folder: String = _player_folder(work.path_join("kit"))
	var client: UpdateClient = _unpicked(work, folder.path_join("updates"), folder, "0.3.15", KIT_BUILD, NEWEST_PREVIEW)
	var download: ReleaseDownload = client.download
	download.listing = JSON.stringify([_release("v" + STABLE)])
	download.manifest = JSON.stringify(UpdateFixture.manifest(UpdateFixture.files(), work.path_join("fixture.zip"),
		STABLE))
	UpdateDowngrade.choose_channel(client, "preview")
	_install(_shared(work), STABLE)
	await client.check(true)
	check(UpdateData.flag(client.activate(true)["ok"]), "activated")
	check_equal(str(_shared(work).read_state().get("channel", "")), "preview", "the channel the player picked")


func test_linux_saves_preview_only_when_the_image_is_swapped() -> void:
	var work: String = UpdateFixture.temp_dir("kit-linux")
	var image: String = work.path_join("app/Revised.AppImage")
	_write(image, "kit image")
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	var client: UpdateClient = UpdateClient.new(settings, _shared(work), UpdateDownload.new())
	client.add_child(client.download)
	_clients.append(client)
	client.force_linux = true
	client.image_override = image
	client.installed_version = "0.3.15"
	client.engine_build = KIT_BUILD
	UpdateDowngrade.choose_channel(client, "preview")
	check_equal(settings.channel(), "preview", "the choice shows")
	check_equal(settings.followed_channel(), "stable", "nothing saved yet")
	var listing: String = JSON.stringify([_release("v" + NEWEST_PREVIEW, true)])
	var offered: Dictionary = UpdateDowngrade.offer(client, listing, {"ok": true, "update": false, "candidate": {}})
	check(UpdateData.flag(offered["update"]), "offered")
	var staged: String = work.path_join("app/.staged")
	_write(staged, "#!/bin/sh\necho EAWR_SELF_CHECK_OK\n")
	client.candidate = offered["candidate"]
	client.staged_image = staged
	client.manifest = {"version": NEWEST_PREVIEW, "channel": "preview", "build_id": "p",
		"archive": {"name": "a", "size": FileAccess.get_file_as_bytes(staged).size(),
			"sha256": FileAccess.get_sha256(staged)}}
	var done: Dictionary = client.activate(true)
	check(UpdateData.flag(done["ok"]), "image swapped: %s" % str(done.get("error", "")))
	check_equal(settings.followed_channel(), "preview", "saved for the image that starts now")

extends "res://tests/downgrade_case.gd"
## launcher#223 review: until the older stable has really started, the preview the player is on stays the one the
## folder starts; and after going back, Preview offers it again on Linux too. The folder launcher of an already
## published preview reads the saved channel and hands over with it, which is what _next_start runs.

const OLDER_PREVIEW: String = "0.3.15-preview.1"


class FailingDownload:
	extends ReleaseDownload

	func download_archive(_url: String, _part_path: String, _expected_size: int, _expected_sha256: String,
			_token: String = "", _accept: String = "") -> Dictionary:
		return {"ok": false, "status": 404, "headers": {}, "error": "HTTP 404", "refused": true}


## An unzipped older preview, updated by the launcher to PREVIEW in the kit's own updates/.
func _updated_kit(name: String) -> Dictionary:
	var work: String = UpdateFixture.temp_dir(name)
	var folder: String = _player_folder(work.path_join("kit"))
	var kit: UpdateStore = UpdateStore.new(folder.path_join("updates"))
	_install(kit, PREVIEW)
	kit.activate(PREVIEW, "b")
	kit.confirm(PREVIEW)
	var client: UpdateClient = _client(work, kit.root, kit.version_dir(PREVIEW))
	client.settings.set_channel("preview")
	_install(_shared(work), STABLE)
	return {"work": work, "folder": folder, "kit": kit, "client": client}


## What the next start from the unzipped folder of `release` hands over to ("" = the folder's own launcher).
func _next_start(world: Dictionary, release: String = OLDER_PREVIEW) -> String:
	var work: String = world["work"]
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	var store: UpdateStore = UpdateStore.new(str(world["folder"]).path_join("updates"))
	settings.kit = store
	var fresh: UpdateClient = UpdateClient.new(settings, store, UpdateDownload.new())
	fresh.add_child(fresh.download)
	fresh.installed_version = release
	fresh.legacy_root = _shared(work).root
	_clients.append(fresh)
	return str(UpdateHandover.on_start(fresh, str(world["folder"])).get("version", ""))


## Picks Stable in the updates panel; the panel stays for the caller to answer and close.
func _pick_stable(client: UpdateClient) -> UpdatesPanel:
	var panel: UpdatesPanel = UpdatesPanel.new(client)
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	await tree.process_frame
	tree.root.add_child(panel)
	await panel._on_channel(0)
	for frame: int in 5:
		await tree.process_frame
	return panel


func _close(panel: UpdatesPanel) -> void:
	(Engine.get_main_loop() as SceneTree).root.remove_child(panel)
	panel.remove_child(panel.client)
	panel.free()


func _choose_stable(world: Dictionary, yes: bool) -> void:
	var client: UpdateClient = world["client"]
	var panel: UpdatesPanel = await _pick_stable(client)
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var dialog: ConfirmationDialog = panel.get("_confirm")
	check(dialog.visible, "precondition: the question is open")
	check_equal(client.settings.channel(), "stable", "the list and the strip show the choice")
	dialog.hide()
	if yes:
		dialog.confirmed.emit()
	else:
		dialog.canceled.emit()
	for frame: int in 10:
		await tree.process_frame
	_close(panel)


func test_no_then_a_restart_keeps_the_preview() -> void:
	var world: Dictionary = _updated_kit("return-no")
	check_equal(_next_start(world), PREVIEW, "control: the folder hands over to the installed preview")
	await _choose_stable(world, false)
	check_equal(_next_start(world), PREVIEW, "after No the next start still runs the preview")


func test_a_failed_download_then_a_restart_keeps_the_preview() -> void:
	var world: Dictionary = _updated_kit("return-fail")
	var client: UpdateClient = world["client"]
	var good: ReleaseDownload = client.download
	var failing: FailingDownload = FailingDownload.new()
	failing.listing = good.listing
	failing.manifest = good.manifest
	UpdateStore.remove_tree(_shared(str(world["work"])).root)
	client.remove_child(good)
	good.free()
	client.download = failing
	client.add_child(failing)
	await _choose_stable(world, true)
	check(_shared(str(world["work"])).read_pointer("current.json").is_empty(), "nothing selected")
	check_equal(_project(str(world["folder"])), PROJECT, "folder untouched")
	check_equal(_next_start(world), PREVIEW, "the next start still runs the preview")


func test_a_stable_that_never_comes_up_ends_on_the_preview_that_worked() -> void:
	var world: Dictionary = _updated_kit("return-rollback")
	await _choose_stable(world, true)
	var stub: Node = _stub(str(world["work"]), str(world["folder"]))
	check_equal(stub.call("_target_version"), STABLE, "precondition: stable selected")
	check_equal([stub.call("_may_try", STABLE), stub.call("_may_try", STABLE), stub.call("_may_try", STABLE)],
		[true, true, false], "tried twice, then the folder's own launcher")
	stub.free()
	check_equal(_next_start(world), PREVIEW, "which hands over to the preview that worked")


func test_a_preview_whose_service_never_answered_keeps_the_preview() -> void:
	var world: Dictionary = _updated_kit("return-down")
	var client: UpdateClient = world["client"]
	client.installed_version = "0.0.0"
	_close(await _pick_stable(client))
	check_equal(client.settings.followed_channel(), "preview", "nothing has switched")
	check_equal(client.settings.channel(), "stable", "but the choice shows")
	check_equal(_next_start(world), PREVIEW, "the next start still runs the preview")


func test_removing_private_access_keeps_the_preview() -> void:
	for release: String in [OLDER_PREVIEW, STABLE]:
		var world: Dictionary = _updated_kit("return-private-" + release)
		var client: UpdateClient = world["client"]
		check(client.settings.set_private_access("owner/name", "t".repeat(30)), "access saved")
		check(client.settings.set_channel("private"), "private chosen")
		check_equal(_next_start(world, release), PREVIEW, "control: on Private the %s folder hands over" % release)
		check(client.settings.clear_private_access(), "access removed")
		check_equal(client.settings.channel(), "preview", "the preview it runs is the channel")
		check_equal(_next_start(world, release), PREVIEW, "and the %s folder still starts it" % release)


func test_a_newer_stable_saves_the_channel_once_it_has_come_up() -> void:
	var work: String = UpdateFixture.temp_dir("return-upgrade")
	var folder: String = _player_folder(work.path_join("kit"))
	var kit: UpdateStore = UpdateStore.new(folder.path_join("updates"))
	var client: UpdateClient = _client(work, kit.root, folder)
	client.settings.set_channel("preview")
	UpdateDowngrade.choose_channel(client, "stable")
	check_equal(client.settings.followed_channel(), "preview", "nothing has switched yet")
	check_equal(client.settings.channel(), "stable", "but the choice shows")
	_install(kit, "0.3.15")
	kit.activate("0.3.15", "b")
	client.installed_version = "0.3.15"
	UpdateHandover.on_start(client, kit.version_dir("0.3.15"))
	check_equal(client.settings.followed_channel(), "stable", "saved once the stable runs")
	UpdateDowngrade.choose_channel(client, "preview")
	check_equal(client.settings.channel(), "preview", "a later choice replaces it")


func test_linux_offers_the_left_preview_again() -> void:
	var work: String = UpdateFixture.temp_dir("return-linux")
	var image: String = work.path_join("app/Revised.AppImage")
	_write(image, "preview image")
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	var store: UpdateStore = _shared(work)
	var client: UpdateClient = UpdateClient.new(settings, store, UpdateDownload.new())
	client.add_child(client.download)
	_clients.append(client)
	client.force_linux = true
	client.image_override = image
	client.installed_version = PREVIEW
	# The preview came in through the launcher's own update: its confirmed start records it.
	settings.set_channel("preview")
	UpdateJsonFile.write(UpdateAppImage.active_path(image), {"channel": "preview", "version": PREVIEW})
	UpdateImageFlow.record_confirmed(client)
	settings.set_channel("stable")
	var staged: String = work.path_join("app/.staged")
	_write(staged, "#!/bin/sh\necho EAWR_SELF_CHECK_OK\n")
	client.candidate = {"version": STABLE, "downgrade": true}
	client.staged_image = staged
	client.manifest = {"version": STABLE, "channel": "stable", "build_id": "s",
		"archive": {"name": "a", "size": FileAccess.get_file_as_bytes(staged).size(),
			"sha256": FileAccess.get_sha256(staged)}}
	var done: Dictionary = client.activate(true)
	check(UpdateData.flag(done["ok"]), "image swapped: %s" % str(done.get("error", "")))
	check(not UpdateData.dict(store.read_state().get("highest")).has("preview"), "the left preview is forgotten")
	var listing: String = JSON.stringify([{"tag_name": "v" + PREVIEW, "draft": false, "prerelease": true, "assets": [
		{"name": "update-manifest-linux.json", "browser_download_url": "https://github.com/x/y/releases/download/p/m.json"}]}])
	var highest: String = str(UpdateData.dict(store.read_state().get("highest")).get("preview", ""))
	check(UpdateData.flag(UpdateFeed.choose(listing, "preview", STABLE, highest, false, false, "Linux")["update"]),
		"and Preview offers it again")

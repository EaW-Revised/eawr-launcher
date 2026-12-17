extends TestCase
## launcher#223: choosing Stable on a preview newer than every stable offers that stable, asks, installs it where its
## launcher looks, and keeps it selected from the folder the player unzipped. Real UpdateStore / UpdateClient /
## UpdatesPanel objects in temporary folders; the release list and the manifest are answered by the test.

const PREVIEW: String = "0.3.15-preview.3"
const STABLE: String = "0.3.14.2"
const PROJECT: String = "config_version=5\r\n\r\n[application]\r\n\r\nconfig/name=\"Revised Launcher\"\r\nrun/main_scene=\"res://main.tscn\"\r\n"

var _clients: Array[UpdateClient] = []


class ReleaseDownload:
	extends UpdateDownload
	var listing: String = ""
	var manifest: String = ""

	func get_bytes(url: String, _request_headers: PackedStringArray, _max_bytes: int, _token: String = "") -> Dictionary:
		var body: String = listing if url == UpdateClient.LISTING_URL else manifest
		return {"ok": true, "status": 200, "headers": {}, "body": body.to_utf8_buffer(), "error": ""}


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for client: UpdateClient in _clients:
			if is_instance_valid(client):
				if client.download.get_parent() == null:
					client.download.free()
				client.free()


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _install(store: UpdateStore, version: String) -> void:
	_write(store.version_dir(version).path_join("EAWR.exe"), "program " + version)
	store.mark_verified(version, "m")


## A folder the player unzipped, with what the hand-over checks for.
func _player_folder(path: String) -> String:
	for file_name: String in ["EAWR.exe", "Revised Launcher.exe", "launcher/main.tscn"]:
		_write(path.path_join(file_name), "x")
	_write(path.path_join("launcher/project.godot"), PROJECT)
	return path


func _download(work: String, stable: String = STABLE) -> ReleaseDownload:
	var zip: String = work.path_join("fixture.zip")
	UpdateFixture.write_zip(zip, UpdateFixture.files())
	var download: ReleaseDownload = ReleaseDownload.new()
	download.listing = JSON.stringify([UpdateFixture.listing("v" + PREVIEW, true), UpdateFixture.listing("v" + stable),
		UpdateFixture.listing("v0.3.14.1")])
	download.manifest = JSON.stringify(UpdateFixture.manifest(UpdateFixture.files(), zip, stable))
	return download


## A Windows install whose store is `store_root`, running `installed` from `running` (a player folder), with the
## Stable channel chosen and the older release already staged in the shared store.
func _client(work: String, store_root: String, running: String, installed: String = PREVIEW) -> UpdateClient:
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	var store: UpdateStore = UpdateStore.new(store_root)
	settings.kit = store
	settings.set_channel("stable")
	var download: ReleaseDownload = _download(work)
	var client: UpdateClient = UpdateClient.new(settings, store, download)
	client.add_child(download)
	client.installed_version = installed
	client.legacy_root = work.path_join("userdata/updates")
	client.player_root = running
	_clients.append(client)
	return client


func _shared(work: String) -> UpdateStore:
	return UpdateStore.new(work.path_join("userdata/updates"))


func _project(folder: String) -> String:
	return FileAccess.get_file_as_string(folder.path_join("launcher/project.godot"))


## The hand-over stub of the player's folder, reading the shared store.
func _stub(work: String, folder: String) -> Node:
	var script: GDScript = load("res://handover/handover_stub.gd")
	var stub: Node = script.new()
	stub.set("updates_root", _shared(work).root)
	stub.set("player_root", folder)
	return stub


func test_only_a_newer_preview_is_offered_the_newest_stable() -> void:
	var listing: String = JSON.stringify([UpdateFixture.listing("v0.3.14.1"), UpdateFixture.listing("v" + PREVIEW, true),
		UpdateFixture.listing("v" + STABLE)])
	var offered: Dictionary = UpdateFeed.older_stable(listing, PREVIEW)
	check(UpdateData.flag(offered["update"]), "offered")
	var candidate: Dictionary = offered["candidate"]
	check_equal(candidate["version"], STABLE, "the newest stable")
	check(UpdateDowngrade.is_downgrade(candidate), "flagged")
	check(not UpdateData.flag(UpdateFeed.older_stable(listing, "0.3.15")["update"]), "a stable install never goes back")
	check(not UpdateData.flag(UpdateFeed.older_stable(listing, "0.3.14.1")["update"]), "nor an older stable")
	check(not UpdateData.flag(UpdateFeed.older_stable(listing, "0.3.14-preview.1")["update"]),
		"a stable newer than the preview is an ordinary update")
	check(not UpdateData.flag(UpdateFeed.older_stable(listing, PREVIEW, "0.3.15")["update"]),
		"never below a stable this install already accepted")


func test_the_check_offers_it_only_on_the_stable_channel_of_a_public_build() -> void:
	var work: String = UpdateFixture.temp_dir("downgrade-check")
	var folder: String = _player_folder(work.path_join("kit"))
	var client: UpdateClient = _client(work, folder.path_join("updates"), folder)
	var result: Dictionary = await client.check(true)
	check(UpdateData.flag(result.get("update")), "offered: %s" % str(result.get("error", "")))
	check_equal(client.candidate["version"], STABLE, "version")
	check(UpdateDowngrade.is_downgrade(client.candidate), "as a downgrade")
	check_contains(client.confirm_reason(), "may not load in stable", "the warning")
	check_contains(client.confirm_reason(), "kept, not deleted", "saves are kept")
	check_equal(client.settings.available_version(), STABLE, "remembered")
	check(not client.settings.update_pending(PREVIEW), "but not as a newer version")
	check(not UpdateNotice.spacing_skips(client.settings, PREVIEW, false, int(Time.get_unix_time_from_system())),
		"so a preview on Stable checks at every start")
	client.settings.set_channel("preview")
	result = await client.check(true)
	check(not UpdateData.flag(result.get("update")), "Preview never offers to go back")
	client.settings.set_channel("stable")
	client.running_folder = "kit-0.3.15-kit.1"
	result = await client.check(true)
	check(not UpdateData.flag(result.get("update")), "a private test kit is not offered it")
	client.running_folder = ""
	client.legacy_root = ""
	result = await client.check(true)
	check(not UpdateData.flag(result.get("update")), "no shared store, no offer: it could not be kept selected")


func test_going_back_from_a_fresh_preview_folder_sticks() -> void:
	var work: String = UpdateFixture.temp_dir("downgrade-fresh")
	var folder: String = _player_folder(work.path_join("kit"))
	var client: UpdateClient = _client(work, folder.path_join("updates"), folder)
	_write(work.path_join("save.dat"), "preview save")
	UpdateJsonFile.write(work.path_join("settings.json"),
		{"other": 7, "updates": {"channel": "preview", "available_version": "9.0.0", "dismissed_version": "9.0.0"}})
	var shared: UpdateStore = _shared(work)
	_install(shared, STABLE)
	await client.check(true)
	check_equal(UpdateDowngrade.store_for(client).root, shared.root, "it goes where the stable launcher looks")
	var asked: Dictionary = await client.fetch_and_stage(false)
	check(asked.get("confirm") != null, "asks first")
	check(shared.read_pointer("current.json").is_empty(), "nothing selected before the yes")
	check_equal(_project(folder), PROJECT, "nothing changed before the yes")
	check(UpdateData.flag((await client.fetch_and_stage(true))["ok"]), "staged")
	var done: Dictionary = client.activate(false)
	check(UpdateData.flag(done["ok"]), "activated: %s" % str(done.get("error", "")))
	check_equal(str(shared.read_pointer("current.json")["version"]), STABLE, "selected in the shared store")
	check_equal(shared.pending_confirm(), STABLE, "on probation until it has come up")
	check(client.store.read_pointer("current.json").is_empty(), "the kit's own store selects nothing new")
	check_contains(_project(folder), "handover_stub.tscn", "the folder starts through the hand-over")
	check_equal(FileAccess.get_file_as_string(folder.path_join("launcher/project.godot.before-handover")), PROJECT,
		"with its own start scene kept")
	var user: Dictionary = UpdateJsonFile.read(work.path_join("settings.json"))
	var updates: Dictionary = user["updates"]
	check_equal(updates.get("channel"), "stable", "what a launcher before 0.2.7 reads")
	check(not updates.has("available_version") and not updates.has("dismissed_version"), "no preview leftovers")
	check_equal(user.get("other"), 7.0, "other settings kept")
	var state: Dictionary = shared.read_state()
	check_equal(state.get(UpdateDowngrade.MARKER), STABLE, "marked")
	check(not state.has("channel") and not state.has("kit_release"), "no per-kit values in the shared store")
	check_equal(FileAccess.get_file_as_string(work.path_join("save.dat")), "preview save", "saves untouched")
	check_equal(UpdateLegacy.run(shared.root, work.path_join("newer/updates"), work.path_join("newer"), "0.3.15").get("kept"),
		"chosen stable", "a newer kit does not clear the store away")


func test_a_stable_that_never_comes_up_is_tried_twice_and_one_that_does_stays() -> void:
	var work: String = UpdateFixture.temp_dir("downgrade-loop")
	var folder: String = _player_folder(work.path_join("kit"))
	var client: UpdateClient = _client(work, folder.path_join("updates"), folder)
	var shared: UpdateStore = _shared(work)
	_install(shared, STABLE)
	await client.check(true)
	client.activate(true)
	var stub: Node = _stub(work, folder)
	check_equal(stub.call("_target_version"), STABLE, "the old shortcut leads to stable")
	check_equal([stub.call("_may_try", STABLE), stub.call("_may_try", STABLE), stub.call("_may_try", STABLE)],
		[true, true, false], "a stable that never comes up cannot trap the player")
	# What launcher 0.2.5 does when it has come up: no marker file, only the probation ends.
	var state: Dictionary = shared.read_state()
	state["pending_confirm"] = ""
	state["handoff_tries"] = 0
	shared.write_state(state)
	for start: int in 4:
		check_equal(stub.call("_may_try", STABLE), true, "start %d stays on stable" % start)
	stub.free()


func test_from_a_preview_the_kit_installed_the_unzipped_folder_is_pointed() -> void:
	var work: String = UpdateFixture.temp_dir("downgrade-managed")
	var folder: String = _player_folder(work.path_join("kit"))
	var kit: UpdateStore = UpdateStore.new(folder.path_join("updates"))
	_install(kit, PREVIEW)
	kit.activate(PREVIEW, "b")
	kit.confirm(PREVIEW)
	var client: UpdateClient = _client(work, kit.root, kit.version_dir(PREVIEW))
	_install(_shared(work), STABLE)
	await client.check(true)
	check_equal(UpdateDowngrade.start_folder(client), folder, "the folder around the kit's store")
	check(UpdateData.flag(client.activate(true)["ok"]), "activated")
	check_contains(_project(folder), "handover_stub.tscn", "the shortcut's folder is pointed at stable")
	check_equal(str(kit.read_pointer("current.json")["version"]), PREVIEW, "the preview stays installed")
	check(kit.is_verified(PREVIEW), "and whole")


func test_from_the_old_shared_store_the_same_store_is_used() -> void:
	var work: String = UpdateFixture.temp_dir("downgrade-shared")
	var folder: String = _player_folder(work.path_join("first-stable"))
	check_equal(UpdateOriginalHeal.heal_folder(folder), UpdateOriginalHeal.Result.HEALED, "healed by the older update")
	var shared: UpdateStore = _shared(work)
	_install(shared, PREVIEW)
	shared.activate(PREVIEW, "b")
	shared.confirm(PREVIEW)
	_install(shared, STABLE)
	var client: UpdateClient = _client(work, shared.root, shared.version_dir(PREVIEW))
	await client.check(true)
	check_equal(UpdateDowngrade.store_for(client), client.store, "its own store")
	var done: Dictionary = client.activate(true)
	check(UpdateData.flag(done["ok"]), "activated: %s" % str(done.get("error", "")))
	check_equal(str(shared.read_pointer("current.json")["version"]), STABLE, "stable selected")
	check_equal(str(shared.read_pointer("previous.json")["version"]), PREVIEW, "the preview is N-1")
	check(not shared.read_state().has("channel"), "no channel stays behind for a later preview to read as Stable")
	var stub: Node = _stub(work, folder)
	check_equal(stub.call("_target_version"), STABLE, "the healed folder follows")
	stub.free()
	# Back to Preview later: nothing remembered in this store blocks it.
	var listing: String = JSON.stringify([UpdateFixture.listing("v" + PREVIEW, true), UpdateFixture.listing("v" + STABLE)])
	var highest: String = str(UpdateData.dict(shared.read_state().get("highest")).get("preview", ""))
	var chosen: Dictionary = UpdateFeed.choose(listing, "preview", STABLE, highest, false, shared.is_verified(highest))
	check(UpdateData.flag(chosen["update"]), "the preview is offered again")
	# A launcher of 0.2.7 or newer in that preview follows its own release, whatever the older one saved per user.
	var back: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	back.kit = shared
	back.note_release(PREVIEW, false)
	check_equal(back.channel(), "preview", "the returned preview reads Preview")


func test_a_folder_that_opted_out_refuses_before_any_change() -> void:
	var work: String = UpdateFixture.temp_dir("downgrade-optout")
	var folder: String = _player_folder(work.path_join("kit"))
	_write(folder.path_join("launcher/handover.off"), "")
	var client: UpdateClient = _client(work, folder.path_join("updates"), folder)
	await client.check(true)
	var result: Dictionary = await client.fetch_and_stage(true)
	check_equal(str(result["error"]), UpdateDowngrade.OPTED_OUT, "refused with the reason")
	check(not DirAccess.dir_exists_absolute(_shared(work).root), "nothing downloaded")
	_install(_shared(work), STABLE)
	check_equal(str(client.activate(true)["error"]), UpdateDowngrade.OPTED_OUT, "nor selected")
	check(_shared(work).read_pointer("current.json").is_empty(), "no selection")
	check_equal(_project(folder), PROJECT, "folder untouched")


func test_choosing_stable_asks_at_once_and_a_no_changes_nothing() -> void:
	var work: String = UpdateFixture.temp_dir("downgrade-panel")
	var folder: String = _player_folder(work.path_join("kit"))
	var client: UpdateClient = _client(work, folder.path_join("updates"), folder)
	client.settings.set_channel("preview")
	_install(_shared(work), STABLE)
	var panel: UpdatesPanel = UpdatesPanel.new(client)
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.add_child(panel)
	var restarts: Array[String] = []
	panel.restart_requested.connect(func(version: String) -> void: restarts.append(version))
	await panel._on_channel(0)
	for frame: int in 5:
		await tree.process_frame
	var dialog: ConfirmationDialog = panel.get("_confirm")
	check(dialog.visible, "the question is open")
	check_contains(dialog.dialog_text, "Go back to stable %s?" % STABLE, "what it offers")
	check_contains(dialog.dialog_text, "may not load in stable", "the warning")
	dialog.hide()
	dialog.canceled.emit()
	await tree.process_frame
	check(restarts.is_empty() and _shared(work).read_pointer("current.json").is_empty(), "no: nothing installed")
	check_equal(_project(folder), PROJECT, "no: nothing changed")
	var strip: Dictionary = UpdateStripSnapshot.strip(panel)
	check_equal(strip["actions"], ["back", "notes"], "the offer stays in the strip")
	check_contains(str(strip["text"]), "older than your preview", "and says what it is")
	dialog.dialog_text = ""
	panel._offer_startup_update()
	check_equal(dialog.dialog_text, "", "never pushed at startup")
	panel.update_now()
	await tree.process_frame
	check_contains(dialog.dialog_text, "Go back to stable", "the strip's button asks too")
	dialog.hide()
	dialog.confirmed.emit()
	for frame: int in 10:
		await tree.process_frame
	check_equal(restarts, [STABLE] as Array[String], "yes: installs and restarts into it")
	check_equal(str(_shared(work).read_pointer("current.json")["version"]), STABLE, "selected")
	tree.root.remove_child(panel)
	_clients.erase(client)
	panel.free()

extends TestCase
## Issue #96: after an in-launcher update every start path ends in the selected version. The scenarios are real
## UpdateStore / UpdateClient / UpdatesPanel / UpdateFeed objects in temporary folders; no UI is shown.

const ORIGINAL: String = "portable-kit"

var _clients: Array[UpdateClient] = []


## The clients are nodes: free them with the test.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for client: UpdateClient in _clients:
			if is_instance_valid(client):
				client.free()


func _client(name: String, versions: PackedStringArray = ["0.3.11"]) -> UpdateClient:
	var work: String = UpdateFixture.temp_dir(name)
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	settings.set_enabled(true)
	var store: UpdateStore = UpdateStore.new(work.path_join("updates"))
	DirAccess.make_dir_recursive_absolute(store.versions_dir())
	for version: String in versions:
		DirAccess.make_dir_recursive_absolute(store.version_dir(version))
		store.mark_verified(version, "m")
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(settings, store, download)
	client.add_child(download)
	_clients.append(client)
	return client


## One start of the launcher in `folder` with the game release `installed`; returns the versions it hands over to.
func _start(client: UpdateClient, installed: String, folder: String) -> Array[String]:
	client.installed_version = installed
	var target: Dictionary = UpdateHandover.on_start(client, folder)
	var seen: Array[String] = []
	if not target.is_empty():
		seen.append(str(target["version"]))
	return seen


func _apply(client: UpdateClient, version: String) -> void:
	client.manifest = {"version": version, "build_id": "b-" + version}
	client.candidate = {"version": version, "folder": version}
	check(UpdateData.flag(client.activate(false)["ok"]), "update to %s selected" % version)


func _portable(client: UpdateClient) -> String:
	return client.store.root.get_base_dir().path_join(ORIGINAL)


func test_relaunch_through_the_original_folder_runs_the_updated_version() -> void:
	var client: UpdateClient = _client("handover-a")
	_apply(client, "0.3.11")
	var new_folder: String = client.store.version_dir("0.3.11")
	# The new version's own first start confirms it and hands over to nothing.
	check_equal(_start(client, "0.3.11", new_folder), [] as Array[String], "the managed folder never hands over")
	check_equal(client.store.pending_confirm(), "", "the new version confirmed")
	# Every later start of the original folder (Revised Launcher.exe, shortcut, EAWR.exe, unzipped folder) hands over.
	for start: int in 5:
		check_equal(_start(client, "0.3.9", _portable(client)), ["0.3.11"] as Array[String], "original start %d runs 0.3.11" % start)
	# The target is a managed folder: it does not hand over again (no ping-pong).
	check_equal(_start(client, "0.3.11", new_folder), [] as Array[String], "no ping-pong from the target")


func test_the_updated_version_can_update_again() -> void:
	var client: UpdateClient = _client("handover-b")
	_apply(client, "0.3.11")
	_start(client, "0.3.11", client.store.version_dir("0.3.11"))
	var listing: String = JSON.stringify([UpdateFixture.listing("v0.3.12"), UpdateFixture.listing("v0.3.11")])
	var highest: String = str(client._highest().get("stable", ""))
	check_equal(highest, "0.3.11", "the watermark is the installed update")
	check(UpdateData.flag(UpdateFeed.choose(listing, "stable", "0.3.11", highest, true).get("update")), "0.3.12 is offered to the updated version")
	# C selected on top of B: the original folder now runs C.
	DirAccess.make_dir_recursive_absolute(client.store.version_dir("0.3.12"))
	client.store.mark_verified("0.3.12", "m")
	_apply(client, "0.3.12")
	_start(client, "0.3.12", client.store.version_dir("0.3.12"))
	check_equal(_start(client, "0.3.9", _portable(client)), ["0.3.12"] as Array[String], "the original folder follows the newest selection")


func test_the_original_folder_stays_when_it_is_the_newest() -> void:
	var client: UpdateClient = _client("handover-c")
	_apply(client, "0.3.11")
	_start(client, "0.3.11", client.store.version_dir("0.3.11"))
	check_equal(_start(client, "0.3.11", _portable(client)), [] as Array[String], "same release: nothing changes")
	check_equal(_start(client, "0.3.12", _portable(client)), [] as Array[String], "a newer unzipped package is not replaced by an older update")
	check_equal(_start(client, "0.3.10", _portable(client)), ["0.3.11"] as Array[String], "numeric order: 0.3.10 is older than 0.3.11")


func test_corrupt_or_missing_pointer_falls_back() -> void:
	var client: UpdateClient = _client("handover-d", ["0.3.10", "0.3.11"])
	_apply(client, "0.3.10")
	_apply(client, "0.3.11")
	client.store.confirm("0.3.11")
	var file: FileAccess = FileAccess.open(client.store.root.path_join("current.json"), FileAccess.WRITE)
	file.store_string("{ not json")
	file.close()
	check_equal(_start(client, "0.3.9", _portable(client)), ["0.3.10"] as Array[String], "a corrupt current.json falls back to previous.json")
	DirAccess.remove_absolute(client.store.root.path_join("previous.json"))
	check_equal(_start(client, "0.3.9", _portable(client)), ["0.3.11"] as Array[String], "without both pointers the newest verified folder runs")
	DirAccess.remove_absolute(client.store.version_dir("0.3.11").path_join(".verified"))
	DirAccess.remove_absolute(client.store.version_dir("0.3.10").path_join(".verified"))
	check_equal(_start(client, "0.3.9", _portable(client)), [] as Array[String], "nothing verified: the original folder runs itself")


func test_missing_verified_marker_falls_back() -> void:
	var client: UpdateClient = _client("handover-e", ["0.3.10", "0.3.11"])
	_apply(client, "0.3.10")
	_apply(client, "0.3.11")
	client.store.confirm("0.3.11")
	DirAccess.remove_absolute(client.store.version_dir("0.3.11").path_join(".verified"))
	check_equal(_start(client, "0.3.9", _portable(client)), ["0.3.10"] as Array[String], "an unverified current is skipped for previous")
	check_equal(client.store.resolve()["note"], "The last update did not complete; running version 0.3.10.", "the fallback says so")


func test_an_unconfirmed_version_is_tried_twice() -> void:
	var client: UpdateClient = _client("handover-f")
	_apply(client, "0.3.11")
	var counts: Array[int] = []
	for start: int in 4:
		counts.append(_start(client, "0.3.9", _portable(client)).size())
	check_equal(counts, [1, 1, 0, 0] as Array[int], "a version that never confirms cannot trap the player")
	client.store.confirm("0.3.11")
	check_equal(_start(client, "0.3.9", _portable(client)), ["0.3.11"] as Array[String], "confirmed: no limit")


func test_updates_off_still_runs_the_selected_version() -> void:
	var client: UpdateClient = _client("handover-g")
	_apply(client, "0.3.11")
	client.store.confirm("0.3.11")
	client.settings.set_enabled(false)
	check_equal(_start(client, "0.3.9", _portable(client)), ["0.3.11"] as Array[String], "turning checks off keeps the installed version")


func test_a_launcher_below_the_watermark_offers_the_installed_version() -> void:
	var client: UpdateClient = _client("handover-h")
	_apply(client, "0.3.11")
	client.store.confirm("0.3.11")
	var listing: String = JSON.stringify([UpdateFixture.listing("v0.3.11")])
	var highest: String = str(client._highest().get("stable", ""))
	check_equal(highest, "0.3.11", "the watermark is the installed update")
	# The old launcher (0.3.9) runs below the watermark: the installed version is offered, not "latest".
	check(UpdateData.flag(UpdateFeed.choose(listing, "stable", "0.3.9", highest, true, client.store.is_verified(highest)).get("update")),
		"0.3.11 is offered to the older launcher")
	# Not installed (folder gone): the watermark still hides it, so nothing is offered that cannot be switched to.
	check(not UpdateData.flag(UpdateFeed.choose(listing, "stable", "0.3.9", highest, true, false).get("update")), "not installed: no offer")
	# The version that is running is never offered again.
	check(not UpdateData.flag(UpdateFeed.choose(listing, "stable", "0.3.11", highest, true, true).get("update")), "running version: latest")
	# A release older than the watermark stays hidden.
	var older: String = JSON.stringify([UpdateFixture.listing("v0.3.10")])
	check(not UpdateData.flag(UpdateFeed.choose(older, "stable", "0.3.9", highest, true, true).get("update")), "below the watermark stays hidden")

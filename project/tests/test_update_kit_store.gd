extends TestCase
## game#10141: each kit keeps its updates inside its own folder, the Stable channel never starts a preview, a folder
## that cannot be written says so, and the old shared store is removed once nothing from it runs.

const HEALED_PROJECT: String = "config_version=5\r\n\r\n[application]\r\n\r\nconfig/name=\"Revised Launcher\"\r\nrun/main_scene=\"res://main.tscn\"\r\n"
const PREVIEW: String = "0.3.15-preview.1"

var _clients: Array[UpdateClient] = []


class RecordingDownload:
	extends UpdateDownload
	## Answers every list request itself and records its headers.
	var seen: Array[PackedStringArray] = []
	var etag: String = ""

	func get_bytes(_url: String, request_headers: PackedStringArray, _max_bytes: int, _token: String = "") -> Dictionary:
		seen.append(request_headers)
		return {"ok": true, "status": 200, "headers": {"etag": etag}, "body": "[]".to_utf8_buffer(), "error": ""}


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for client: UpdateClient in _clients:
			if is_instance_valid(client):
				if client.download.get_parent() == null:  # _ready adopts it, and a client outside the tree never gets one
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


## A client over the store of the kit at `kit`, set up as UpdateHome does. Kits share one settings file, as they share
## one user data folder.
func _kit(work: String, kit: String, installed: String, versions: PackedStringArray = [], download: UpdateDownload = null) -> UpdateClient:
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	DirAccess.make_dir_recursive_absolute(work.path_join(kit))
	var store: UpdateStore = UpdateStore.new(UpdateHome.store_root(work.path_join(kit)))
	settings.kit = store
	for version: String in versions:
		_install(store, version)
		store.activate(version, "b")
		store.confirm(version)
	var used: UpdateDownload = download if download != null else UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(settings, store, used)
	client.add_child(used)
	client.installed_version = installed
	_clients.append(client)
	return client


func _start(client: UpdateClient) -> String:
	var kit: String = client.store.root.get_base_dir()
	return str(UpdateHandover.on_start(client, kit).get("version", ""))


func test_a_stable_and_a_preview_kit_follow_their_own_channel() -> void:
	var work: String = UpdateFixture.temp_dir("two-kits")
	# What 0.2.6 left in the user's file: ignored by both kits.
	UpdateJsonFile.write(work.path_join("settings.json"), {"updates": {"channel": "preview", "available_version": "9.0.0"}})
	var stable: UpdateClient = _kit(work, "stable-kit", "0.3.14.1")
	var preview: UpdateClient = _kit(work, "preview-kit", PREVIEW, ["0.3.15-preview.2"])
	check_equal(_start(stable), "", "the stable kit never sees the other kit's update")
	check_equal(_start(preview), "0.3.15-preview.2", "the preview kit runs its own, with no setting to flip")
	check_equal(stable.settings.channel(), "stable", "a release kit defaults to Stable")
	check_equal(preview.settings.channel(), "preview", "a pre-release kit defaults to Preview")
	check_equal(stable.settings.available_version(), "", "no known update is taken from the user's file")
	preview.settings.set_available_version("0.3.15-preview.3")
	preview.settings.record_check(500, "")
	check_equal(stable.settings.available_version(), "", "nor from the other kit")
	check_equal(stable.settings.last_check(), 0, "and the other kit's check does not postpone this one's")
	stable.settings.set_channel("preview")
	preview.settings.set_channel("stable")
	check_equal(stable.settings.channel(), "preview", "the choice is this kit's")
	check_equal(preview.settings.channel(), "stable", "and the other keeps its own")
	check_equal(_start(preview), "", "which this kit's hand-over follows")
	stable.settings.set_channel("stable")
	_install(stable.store, "0.3.14.2")
	stable.store.activate("0.3.14.2", "b")
	stable.store.confirm("0.3.14.2")
	check_equal(_start(stable), "0.3.14.2", "the stable kit runs its own update")


func test_installed_versions_follow_the_kits_channel() -> void:
	var work: String = UpdateFixture.temp_dir("channel-default")
	var client: UpdateClient = _kit(work, "kit", PREVIEW, ["0.3.15"])
	check_equal(_start(client), "0.3.15", "a preview kit takes the newer stable it installed")
	var inside: UpdateClient = _kit(work, "kit", "0.3.15")
	UpdateHandover.on_start(inside, inside.store.version_dir("0.3.15"))
	check_equal(inside.settings.channel(), "preview", "and that version still follows the kit's channel")
	# A private test kit reports the plain game version: saved access alone never selects Private.
	var private: UpdateClient = _kit(work, "private-kit", "0.3.16")
	private.settings.set_private_access("owner/name", "t".repeat(30))
	_start(private)
	check_equal(private.settings.channel(), "stable", "Private is only ever a choice")
	check(private.settings.set_channel("private"), "chosen")
	check_equal(private.settings.channel(), "private", "and then followed")
	check(private.settings.clear_private_access(), "access removed")
	check_equal(private.settings.channel(), "stable", "back on Stable")


func test_the_stable_channel_never_starts_a_preview() -> void:
	var work: String = UpdateFixture.temp_dir("channel-switch")
	var client: UpdateClient = _kit(work, "kit", "0.3.14.1", [PREVIEW])
	check_equal(_start(client), "", "game#10141: portable 0.3.14.1 with current %s stays on Stable" % PREVIEW)
	check_equal(client.settings.channel(), "stable", "default channel")
	client.settings.set_channel("preview")
	check_equal(_start(client), PREVIEW, "Preview hands over")
	client.settings.set_channel("stable")
	check_equal(_start(client), "", "and back on Stable it stays")
	check_equal(str(client.store.read_pointer("current.json")["version"]), PREVIEW, "the selection itself is untouched")


func test_switching_to_stable_runs_the_newest_installed_stable() -> void:
	var work: String = UpdateFixture.temp_dir("stable-fallback")
	var client: UpdateClient = _kit(work, "kit", "0.3.14", ["0.3.14.1", PREVIEW])
	check_equal(_start(client), "0.3.14.1", "the stable installed before the preview")
	client.installed_version = "0.3.14.1"
	check_equal(_start(client), "", "a kit as new as that stable runs itself: no downgrade and no restart")
	client.installed_version = "0.3.14.2"
	check_equal(_start(client), "", "a newer kit is never replaced by an older stable")
	client.installed_version = "0.3.14"
	_install(client.store, "0.3.15")
	check_equal(_start(client), "0.3.14.1", "a newer stable still waiting for Install is not started")


func test_private_kit_names_hand_over_as_before() -> void:
	var work: String = UpdateFixture.temp_dir("private-name")
	var client: UpdateClient = _kit(work, "kit", "0.3.14.1", ["kit-0.3.15-kit.1"])
	check_equal(_start(client), "kit-0.3.15-kit.1", "a private kit's tag is not a preview version")


func test_where_the_store_lives() -> void:
	var work: String = UpdateFixture.temp_dir("store-root")
	var kit: String = work.path_join("kit")
	check_equal(UpdateHome.store_root(kit), kit.path_join("updates"), "a portable folder keeps its own")
	var store: UpdateStore = UpdateStore.new(kit.path_join("updates"))
	_install(store, "0.3.15")
	check_equal(UpdateHome.store_root(store.version_dir("0.3.15")), store.root, "an installed version uses the store it is in")
	check_equal(store.running_version(store.version_dir("0.3.15")), "0.3.15", "and is recognised as installed")
	var loose: String = work.path_join("x/updates/versions/unzipped")
	check_equal(UpdateHome.store_root(loose), loose.path_join("updates"), "no .verified marker: an ordinary folder")
	var image: UpdateClient = UpdateHome.client(work.path_join("mount/usr"), "Linux", work.path_join("EAWR.AppImage"))
	_clients.append(image)
	check_equal(image.store.root, UpdateHome.shared_root(), "the AppImage keeps its state in the user data folder")
	check_equal(image.legacy_root, "", "and removes nothing")
	check(image.settings.kit == null, "and keeps its channel per user, as before")


func test_a_folder_that_cannot_be_written_says_so_and_changes_nothing() -> void:
	var work: String = UpdateFixture.temp_dir("read-only")
	_write(work.path_join("not-a-folder"), "x")
	var download: RecordingDownload = RecordingDownload.new()
	var client: UpdateClient = UpdateHome.client(work.path_join("not-a-folder/kit"), "Windows", "")
	_clients.append(client)
	check_equal(client.blocker, UpdateHome.BLOCKED_NOTE, "the one plain note")
	client.download.free()
	client.download = download
	client.add_child(download)
	var result: Dictionary = await client.check(true)
	check_equal(str(result["error"]), UpdateHome.BLOCKED_NOTE, "a check answers with the note")
	check_equal(download.seen.size(), 0, "and sends nothing")
	var shared: String = work.path_join("shared/updates")
	_write(shared.path_join("current.json"), "{}")
	client.legacy_root = shared
	check_equal(UpdateHandover.on_start(client, work.path_join("not-a-folder/kit")).size(), 0, "the folder runs itself")
	check(FileAccess.file_exists(shared.path_join("current.json")), "the old store is left alone")
	var strip: Dictionary = UpdateStripModel.describe({"blocker": client.blocker, "version": "9.9.9"})
	check_equal(str(strip["text"]), UpdateHome.BLOCKED_NOTE, "the strip shows the note")
	check_equal(UpdateData.list(strip["actions"]).size(), 0, "with nothing to press")
	DirAccess.make_dir_recursive_absolute(work.path_join("fine"))
	var free: UpdateClient = UpdateHome.client(work.path_join("fine"), "Windows", "")
	_clients.append(free)
	check_equal(free.blocker, "", "a writable folder updates")


func test_a_kit_never_reads_another_kits_list_validator() -> void:
	var work: String = UpdateFixture.temp_dir("etag")
	var first: RecordingDownload = RecordingDownload.new()
	var second: RecordingDownload = RecordingDownload.new()
	first.etag = "\"e1\""
	second.etag = "\"e2\""
	var one: UpdateClient = _kit(work, "one", "9.9.9", [], first)
	var two: UpdateClient = _kit(work, "two", "9.9.9", [], second)
	one.settings.set_enabled(true)
	await one.check(true)
	await two.check(true)
	await one.check(true)
	check_equal(second.seen[0].size(), 0, "a kit without a cached list asks without a validator")
	check(first.seen[1].has("If-None-Match: \"e1\""), "each kit revalidates its own cached list, not the other's")


## A player folder the issue #96 heal changed, with the backup it kept.
func _healed(base: String, name: String) -> String:
	var folder: String = base.path_join(name)
	for file_name: String in ["EAWR.exe", "Revised Launcher.exe", "launcher/main.tscn"]:
		_write(folder.path_join(file_name), "x")
	_write(folder.path_join("launcher/project.godot"), HEALED_PROJECT)
	check_equal(UpdateOriginalHeal.heal_folder(folder), UpdateOriginalHeal.Result.HEALED, "healed " + name)
	return folder


## {"shared", "remembered", "logged", "log", "kit"}: the old store as 0.2.6 left it, with two healed folders.
func _old_store(name: String) -> Dictionary:
	var base: String = UpdateFixture.temp_dir(name)
	var shared: String = base.path_join("EAWR Mods/updates")
	var store: UpdateStore = UpdateStore.new(shared)
	_install(store, "0.3.14.1")
	_install(store, PREVIEW)
	store.activate("0.3.14.1", "b")
	store.activate(PREVIEW, "b")
	var remembered: String = _healed(base, "remembered")
	var logged: String = _healed(base, "logged")
	store.set_original_folder(remembered)
	for file_name: String in ["staging/x.part", "helper/apply_update_helper.gd", "listing.json"]:
		_write(shared.path_join(file_name), "data")
	_write(base.path_join("EAWR Mods/launcher-settings.json"), "{}")
	var log_path: String = base.path_join("EAWR Viewer/launcher/launcher.log")
	_write(log_path, "2026-12-01 starting %s/godot/Godot_v4.7.2-stable_win64.exe\r\n" % logged
		+ "2026-12-02 starting %s/godot/Godot_v4.7.2-stable_win64.exe\r\n" % store.version_dir(PREVIEW))
	DirAccess.make_dir_recursive_absolute(base.path_join("kit"))
	return {"shared": shared, "remembered": remembered, "logged": logged, "log": log_path, "kit": base.path_join("kit")}


## A kit of `release` next to the old store of `world`.
func _newcomer(world: Dictionary, release: String, name: String = "kit") -> UpdateClient:
	var client: UpdateClient = _kit(str(world["kit"]).get_base_dir(), name, release)
	client.legacy_root = world["shared"]
	return client


func test_the_old_shared_store_is_removed_and_healed_folders_restored() -> void:
	var world: Dictionary = _old_store("migrate")
	var shared: String = world["shared"]
	var client: UpdateClient = _newcomer(world, "0.3.15")
	check_equal(UpdateHandover.on_start(client, str(world["kit"]), str(world["log"])).size(), 0,
		"nothing is taken from the old store")
	for gone: String in ["versions", "versions.removing", "staging", "helper"]:
		check(not DirAccess.dir_exists_absolute(shared.path_join(gone)), gone + " removed")
	for gone: String in ["current.json", "previous.json", "state.json"]:
		check(not FileAccess.file_exists(shared.path_join(gone)), gone + " removed")
	check(FileAccess.file_exists(shared.path_join("listing.json")), "the cached list is not on the removal list")
	check(FileAccess.file_exists(shared.get_base_dir().path_join("launcher-settings.json")), "settings untouched")
	for folder: String in [str(world["remembered"]), str(world["logged"])]:
		check_equal(FileAccess.get_file_as_string(folder.path_join("launcher/project.godot")), HEALED_PROJECT,
			"start scene restored in " + folder.get_file())
	check_equal(client.store.read_state().get(UpdateLegacy.CHECKED), true, "recorded in the kit")
	# An older launcher still on the PC installs into the old place again: this kit has had its look.
	_write(shared.path_join("current.json"), "{}")
	UpdateHandover.on_start(client, str(world["kit"]), str(world["log"]))
	check(FileAccess.file_exists(shared.path_join("current.json")), "once per kit")
	var other: UpdateClient = _newcomer(world, "0.3.15", "second-kit")
	_start(other)
	check(not FileAccess.file_exists(shared.path_join("current.json")), "another kit takes its own look")


func test_a_newer_version_in_the_old_store_is_kept() -> void:
	var world: Dictionary = _old_store("migrate-newer")
	var shared: String = world["shared"]
	var client: UpdateClient = _newcomer(world, "0.3.14.1")
	UpdateHandover.on_start(client, str(world["kit"]), str(world["log"]))
	for version: String in ["0.3.14.1", PREVIEW]:
		check(FileAccess.file_exists(shared.path_join("versions").path_join(version).path_join(".verified")), version + " kept")
	for file_name: String in ["current.json", "previous.json", "state.json", "staging/x.part"]:
		check(FileAccess.file_exists(shared.path_join(file_name)), file_name + " kept")
	check_contains(FileAccess.get_file_as_string(str(world["remembered"]).path_join("launcher/project.godot")),
		"handover_stub.tscn", "the healed folder keeps its way to it")
	check_equal(client.store.read_state().get(UpdateLegacy.CHECKED), true, "once per kit")
	check_equal(UpdateLegacy.run(shared, client.store.root, str(world["kit"]), "0.3.14.1").get("kept"), PREVIEW,
		"named in the result")
	var old: UpdateStore = UpdateStore.new(shared)
	_install(old, "kit-0.3.16-kit.1")
	check_equal(UpdateLegacy.run(shared, client.store.root, str(world["kit"]), "0.3.15").get("kept"), "kit-0.3.16-kit.1",
		"a newer private test kit counts too")
	check_equal(UpdateLegacy.run(shared, client.store.root, str(world["kit"]), "0.0.0").size(), 0,
		"an unknown release judges nothing")
	check(FileAccess.file_exists(shared.path_join("current.json")), "still there")


func test_a_folder_that_is_not_ours_keeps_the_pointers() -> void:
	var world: Dictionary = _old_store("migrate-foreign")
	var shared: String = world["shared"]
	_write(shared.path_join("versions/mine/notes.txt"), "x")
	var result: Dictionary = UpdateLegacy.run(shared, str(world["kit"]).path_join("updates"), str(world["kit"]), "0.3.15")
	check(UpdateData.integer(result.get("freed", 0)) > 0, "the updater's versions are removed")
	check(not DirAccess.dir_exists_absolute(shared.path_join("versions").path_join(PREVIEW)), "version gone")
	check(FileAccess.file_exists(shared.path_join("versions/mine/notes.txt")), "the other folder stays")
	check(FileAccess.file_exists(shared.path_join("current.json")), "and with it the pointer files")


func test_the_cleanup_deletes_only_folders_the_updater_made() -> void:
	var world: Dictionary = _old_store("migrate-leftovers")
	var versions: String = str(world["shared"]).path_join("versions")
	for name: String in ["backup.new", "0.3.16.new", "kit-0.3.16-kit.1.new"]:
		_write(versions.path_join(name).path_join("notes.txt"), "x")
	UpdateLegacy.run(str(world["shared"]), str(world["kit"]).path_join("updates"), str(world["kit"]), "0.3.15")
	check(FileAccess.file_exists(versions.path_join("backup.new/notes.txt")), "a folder the updater never made stays")
	for gone: String in ["0.3.16.new", "kit-0.3.16-kit.1.new", PREVIEW]:
		check(not DirAccess.dir_exists_absolute(versions.path_join(gone)), gone + " removed")


func test_the_cleanup_never_follows_a_linked_versions_folder() -> void:
	var work: String = UpdateFixture.temp_dir("migrate-linked")
	var outside: UpdateStore = UpdateStore.new(work.path_join("elsewhere"))
	_install(outside, "0.3.14")
	var shared: String = work.path_join("shared/updates")
	_write(shared.path_join("current.json"), "{}")
	if not LinkMaker.make(shared.path_join("versions"), outside.versions_dir()):
		print("SKIP test_the_cleanup_never_follows_a_linked_versions_folder: this platform cannot make a directory link")
		return
	var result: Dictionary = UpdateLegacy.run(shared, work.path_join("kit/updates"), work.path_join("kit"), "0.3.15")
	check_equal(result.get("kept"), "link", "the store is left as it is")
	check(FileAccess.file_exists(outside.version_dir("0.3.14").path_join("EAWR.exe")), "nothing behind the link is deleted")
	check(outside.is_verified("0.3.14"), "its marker too")
	check(FileAccess.file_exists(shared.path_join("current.json")), "and the pointer stays")


func test_the_old_store_stays_while_something_from_it_runs() -> void:
	var world: Dictionary = _old_store("migrate-busy")
	var shared: String = world["shared"]
	var client: UpdateClient = _newcomer(world, "0.3.15")
	UpdateLegacy.in_use_override = func(_folder: String) -> bool: return true
	UpdateHandover.on_start(client, str(world["kit"]), str(world["log"]))
	UpdateLegacy.in_use_override = Callable()
	check(not client.store.read_state().has(UpdateLegacy.CHECKED), "not done while busy")
	check(DirAccess.dir_exists_absolute(shared.path_join("versions").path_join(PREVIEW)), "versions kept")
	check(FileAccess.file_exists(shared.path_join("state.json")), "state kept")
	check_contains(FileAccess.get_file_as_string(str(world["remembered"]).path_join("launcher/project.godot")),
		"handover_stub.tscn", "the healed folder keeps its way to the running version")
	UpdateHandover.on_start(client, str(world["kit"]), str(world["log"]))
	check_equal(client.store.read_state().get(UpdateLegacy.CHECKED), true, "done at a later start")
	check(not FileAccess.file_exists(shared.path_join("state.json")), "removed then")


func test_a_version_living_in_the_old_store_removes_nothing() -> void:
	var world: Dictionary = _old_store("migrate-inside")
	var shared: String = world["shared"]
	var running: String = shared.path_join("versions").path_join(PREVIEW)
	check_equal(UpdateHome.store_root(running), shared, "its store is the one it is in")
	check_equal(UpdateLegacy.run(shared, UpdateHome.store_root(running), running, "0.3.15", str(world["log"])).size(), 0,
		"left alone")
	check(FileAccess.file_exists(shared.path_join("current.json")), "pointer kept")


func test_an_installed_version_in_a_kit_heals_no_folder() -> void:
	var work: String = UpdateFixture.temp_dir("no-heal")
	var client: UpdateClient = _kit(work, "kit", "0.3.15", ["0.3.15"])
	var kit: String = work.path_join("kit")
	for file_name: String in ["EAWR.exe", "Revised Launcher.exe", "launcher/main.tscn"]:
		_write(kit.path_join(file_name), "x")
	_write(kit.path_join("launcher/project.godot"), HEALED_PROJECT)
	var log_path: String = work.path_join("launcher.log")
	_write(log_path, "a starting %s/godot/Godot_v4.exe\r\nb starting %s/godot/Godot_v4.exe\r\n"
		% [kit, client.store.version_dir("0.3.15")])
	client.legacy_root = work.path_join("shared/updates")
	UpdateHandover.on_start(client, client.store.version_dir("0.3.15"), log_path)
	check_equal(FileAccess.get_file_as_string(kit.path_join("launcher/project.godot")), HEALED_PROJECT, "the kit is not patched")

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
				client.free()


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _install(store: UpdateStore, version: String) -> void:
	_write(store.version_dir(version).path_join("EAWR.exe"), "program " + version)
	store.mark_verified(version, "m")


## A client over the store of the kit at `kit`; kits share one settings file, as they share one user data folder.
func _kit(work: String, kit: String, installed: String, versions: PackedStringArray = [], download: UpdateDownload = null) -> UpdateClient:
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	DirAccess.make_dir_recursive_absolute(work.path_join(kit))
	var store: UpdateStore = UpdateStore.new(UpdateHome.store_root(work.path_join(kit)))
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


func test_a_stable_and_a_preview_kit_do_not_affect_each_other() -> void:
	var work: String = UpdateFixture.temp_dir("two-kits")
	var stable: UpdateClient = _kit(work, "stable-kit", "0.3.14.1")
	var preview: UpdateClient = _kit(work, "preview-kit", PREVIEW, ["0.3.15-preview.2"])
	preview.settings.set_channel("preview")
	check_equal(_start(preview), "0.3.15-preview.2", "the preview kit runs its own update")
	check_equal(_start(stable), "", "the stable kit never sees it, even on the Preview channel")
	stable.settings.set_channel("stable")
	check_equal(_start(stable), "", "nor on Stable")
	_install(stable.store, "0.3.14.2")
	stable.store.activate("0.3.14.2", "b")
	stable.store.confirm("0.3.14.2")
	check_equal(_start(stable), "0.3.14.2", "the stable kit runs its own update")
	preview.settings.set_channel("preview")
	check_equal(_start(preview), "0.3.15-preview.2", "the preview kit's selection is unchanged")


func test_the_stable_channel_never_starts_a_preview() -> void:
	var work: String = UpdateFixture.temp_dir("channel-switch")
	var client: UpdateClient = _kit(work, "kit", "0.3.14.1", [PREVIEW])
	check_equal(client.settings.channel(), "stable", "default channel")
	check_equal(_start(client), "", "game#10141: portable 0.3.14.1 with current %s stays on Stable" % PREVIEW)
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


func test_the_old_shared_store_is_removed_and_healed_folders_restored() -> void:
	var world: Dictionary = _old_store("migrate")
	var shared: String = world["shared"]
	var client: UpdateClient = _kit(str(world["kit"]).get_base_dir(), "kit", "0.3.14.1")
	client.legacy_root = shared
	client.settings.set_channel("preview")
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
	check(client.settings.shared_store_removed(), "recorded as done")
	# An older launcher still on the PC installs into the old place again: that is left to it.
	_write(shared.path_join("current.json"), "{}")
	UpdateHandover.on_start(client, str(world["kit"]), str(world["log"]))
	check(FileAccess.file_exists(shared.path_join("current.json")), "the removal happens once")


func test_the_old_store_stays_while_something_from_it_runs() -> void:
	var world: Dictionary = _old_store("migrate-busy")
	var shared: String = world["shared"]
	var own: String = str(world["kit"]).path_join("updates")
	UpdateLegacy.in_use_override = func(_folder: String) -> bool: return true
	var result: Dictionary = UpdateLegacy.run(shared, own, str(world["kit"]), str(world["log"]))
	UpdateLegacy.in_use_override = Callable()
	check_equal(result.get("busy"), true, "reported busy")
	check(DirAccess.dir_exists_absolute(shared.path_join("versions").path_join(PREVIEW)), "versions kept")
	check(FileAccess.file_exists(shared.path_join("state.json")), "state kept")
	check_contains(FileAccess.get_file_as_string(str(world["remembered"]).path_join("launcher/project.godot")),
		"handover_stub.tscn", "the healed folder keeps its way to the running version")
	var later: Dictionary = UpdateLegacy.run(shared, own, str(world["kit"]), str(world["log"]))
	check_equal(later.get("busy"), false, "removed at a later start")
	check(UpdateData.integer(later.get("freed", 0)) > 0, "the freed bytes are counted")


func test_a_version_living_in_the_old_store_removes_nothing() -> void:
	var world: Dictionary = _old_store("migrate-inside")
	var shared: String = world["shared"]
	var running: String = shared.path_join("versions").path_join(PREVIEW)
	check_equal(UpdateHome.store_root(running), shared, "its store is the one it is in")
	check_equal(UpdateLegacy.run(shared, UpdateHome.store_root(running), running, str(world["log"])).size(), 0, "left alone")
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

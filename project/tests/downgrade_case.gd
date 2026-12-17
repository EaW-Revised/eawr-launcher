extends TestCase
## The world of the launcher#223 tests: real UpdateStore / UpdateClient objects in temporary folders; the release list
## and the manifest are answered by the test. No tests here (the runner takes test_*.gd only).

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


## A release with both platforms' manifests: the launcher reads the one of the machine the test runs on.
func _release(tag: String, prerelease: bool = false) -> Dictionary:
	var release: Dictionary = UpdateFixture.listing(tag, prerelease)
	UpdateData.list(release["assets"]).append({"name": "update-manifest-linux.json", "browser_download_url":
		"https://github.com/EaW-Revised/EaW-Revised/releases/download/%s/update-manifest-linux.json" % tag})
	return release


func _download(work: String, stable: String = STABLE) -> ReleaseDownload:
	var zip: String = work.path_join("fixture.zip")
	UpdateFixture.write_zip(zip, UpdateFixture.files())
	var download: ReleaseDownload = ReleaseDownload.new()
	download.listing = JSON.stringify([_release("v" + PREVIEW, true), _release("v" + stable), _release("v0.3.14.1")])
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

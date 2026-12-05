class_name UpdateImageFlow
extends RefCounted
## The Linux AppImage half of UpdateClient: download next to the running image and verify it completely, then swap.

## True on a Linux launcher running from an AppImage: updates replace that file instead of installing a version folder.
static func active(client: UpdateClient) -> bool:
	return client.force_linux or not UpdateAppImage.running_image().is_empty()


static func image_of(client: UpdateClient) -> String:
	return client.image_override if not client.image_override.is_empty() else UpdateAppImage.running_image()


static func parse(client: UpdateClient, body: String, tag: String) -> Dictionary:
	if active(client):
		return UpdateManifest.parse_image(body, tag, client.settings.channel())
	return UpdateManifest.parse(body, tag, client.settings.channel())


static func os_name(client: UpdateClient) -> String:
	return "Linux" if client.force_linux else ""


## Downloads the AppImage next to the running one (so the final rename stays on one filesystem) and verifies it
## completely. Does not touch the running image.
static func fetch(client: UpdateClient, version: String) -> Dictionary:
	var image: String = image_of(client)
	if image.is_empty():
		return client._fail("The running AppImage could not be found.")
	var archive: Dictionary = client.manifest["archive"]
	var size: int = UpdateData.integer(archive["size"])
	var folder: DirAccess = DirAccess.open(image.get_base_dir())
	if folder == null:
		return client._fail("The folder of the running AppImage cannot be used.")
	if float(folder.get_space_left()) < float(size) * 1.1:
		return client._fail("There is not enough free disk space (about %d MB needed)." % int(float(size) * 1.1 / 1048576.0))
	var part: String = UpdateAppImage.part_path(image, version)
	var url: String = str(UpdateData.dict(client.candidate["assets"])[str(archive["name"])])
	var got: Dictionary = await client._download_with_retries(url, part, size, str(archive["sha256"]))
	if not client._allowed():
		return client._fail("Updates are off.")
	if not got["ok"]:
		return got
	var path: String = str(got.get("path", part))
	var wrong: String = UpdateAppImage.verify(path, size, str(archive["sha256"]))
	if not wrong.is_empty():
		DirAccess.remove_absolute(path)
		print("eawr-updater: " + UpdateRules.redact(wrong, client.settings.private_token()))
		return client._fail("The update could not be verified. Please try again.")
	client.staged_image = path
	client._say("Version %s is ready to install." % version)
	return {"ok": true, "error": "", "version": version}


static func activate(client: UpdateClient, version: String) -> Dictionary:
	var archive: Dictionary = client.manifest["archive"]
	if client.staged_image.is_empty():
		return client._fail("There is no downloaded update to install.")
	var failed: String = UpdateAppImage.swap(image_of(client), client.staged_image, UpdateData.integer(archive["size"]), str(archive["sha256"]))
	if not failed.is_empty():
		print("eawr-updater: " + UpdateRules.redact(failed, client.settings.private_token()))
		return client._fail("The new version could not be installed; the current version is unchanged.")
	client.staged_image = ""
	if client.settings.channel() != "private":
		var state: Dictionary = client.store.read_state()
		var highest: Dictionary = client._highest()
		highest[client.settings.channel()] = version
		state["highest"] = highest
		client.store.write_state(state)
	return {"ok": true, "error": "", "version": version}


## Starts the sh watchdog (through the native parent when the manager is contained). On failure the old image is put
## back and false returned. The caller then quits.
static func restart(client: UpdateClient, launcher: GameLauncher, watchdog: SessionWatchdog) -> bool:
	var native: bool = watchdog != null and watchdog.configured()
	var arguments: PackedStringArray = PackedStringArray()
	if native:
		arguments = ["--mods", "--user-data", str(launcher.options.get("--user-data", "")),
			"--game-root", str(launcher.options.get("--eawr-game-root", ""))]
	var image: String = image_of(client)
	var command: PackedStringArray = UpdateAppImage.watchdog_arguments(OS.get_process_id(), image, client.store.root, arguments)
	if (native and launcher.handoff_update("/bin/sh", command)) or UpdateApply.start_shell(command) > 0:
		return true
	UpdateAppImage.restore(image)
	return false

class_name UpdateImageFlow
extends RefCounted
## The Linux AppImage half of UpdateClient: download next to the running image and verify it completely, then swap.


static func early_start(root: Control, service: ModsServiceClient) -> bool:
	var tokens: PackedStringArray = OS.get_cmdline_args()
	tokens.append_array(OS.get_cmdline_user_args())
	if tokens.has("--eawr-self-check"):
		root.set_process(false)
		var core: ManagerModel = ManagerModel.new(service)
		if core != null:
			print("EAWR_SELF_CHECK_OK")
		_finish_self_check.call_deferred(root, service, 0 if core != null else 1)
		return true
	var image: String = UpdateAppImage.running_image()
	if not image.is_empty():
		var recovery: String = UpdateAppImage.recover(image)
		if not recovery.is_empty():
			push_error("eawr-updater: " + recovery)
	return false


static func _finish_self_check(root: Control, service: ModsServiceClient, code: int) -> void:
	var tree: SceneTree = root.get_tree()
	service.free()
	root.free()
	tree.quit(code)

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


static func restart_failure_message(client: UpdateClient) -> String:
	if active(client) and client.image_recovery_error:
		return "The update could not be started and the previous AppImage could not be restored. Recovery will be retried on the next start."
	return "The update could not be started; nothing was changed."


static func on_start(client: UpdateClient) -> String:
	if not active(client):
		return ""
	var recovery: String = UpdateAppImage.recover(image_of(client))
	if not recovery.is_empty():
		return recovery
	UpdateAppImage.confirm_start(client.store.root)
	record_confirmed(client)
	return ""


## The active identity is published by the watchdog only after the new process confirms.
static func record_confirmed(client: UpdateClient) -> void:
	var active: Dictionary = UpdateJsonFile.read(UpdateAppImage.active_path(image_of(client)))
	var channel: String = str(active.get("channel", ""))
	var version: String = str(active.get("version", ""))
	if channel not in ["stable", "preview"] or not UpdateVersion.is_valid(version):
		return
	var state: Dictionary = client.store.read_state()
	var highest: Dictionary = client._highest()
	if not highest.has(channel) or UpdateVersion.compare(version, str(highest[channel])) > 0:
		highest[channel] = version
		state["highest"] = highest
		client.store.write_state(state)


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
	var image: String = image_of(client)
	if FileAccess.file_exists(UpdateAppImage.pending_path(image)) or FileAccess.file_exists(UpdateAppImage.previous_path(image)):
		return client._fail("An earlier image update still needs recovery.")
	var wrong: String = UpdateAppImage.verify(client.staged_image, UpdateData.integer(archive["size"]), str(archive["sha256"]))
	if not wrong.is_empty():
		return client._fail("The update could not be verified. Please try again.")
	if UpdateRules.is_linux_name(OS.get_name()) and not UpdateAppImage.self_check(client.staged_image):
		DirAccess.remove_absolute(client.staged_image)
		client.staged_image = ""
		return client._fail("Image did not start.")
	var id: String = Crypto.new().generate_random_bytes(16).hex_encode()
	var pending: Dictionary = {"id": id, "owner": OS.get_process_id(), "channel": str(client.manifest.get("channel", "")),
		"version": version, "build_id": str(client.manifest.get("build_id", "")),
		"sha256": str(archive["sha256"]), "status": "handoff requested", "phase": "preparing"}
	if not UpdateJsonFile.write(UpdateAppImage.pending_path(image), pending):
		return client._fail("The image update could not be recorded.")
	var failed: String = UpdateAppImage.swap(image, client.staged_image, UpdateData.integer(archive["size"]), str(archive["sha256"]), UpdateAppImage.pending_path(image))
	if not failed.is_empty():
		if not FileAccess.file_exists(UpdateAppImage.previous_path(image)):
			DirAccess.remove_absolute(UpdateAppImage.pending_path(image))
		print("eawr-updater: " + UpdateRules.redact(failed, client.settings.private_token()))
		return client._fail("The new version could not be installed; the current version is unchanged.")
	client.staged_image = ""
	return {"ok": true, "error": "", "version": version}


## Starts the sh watchdog (through the native parent when the manager is contained). On failure the old image is put
## back and false returned. The caller then quits.
static func restart(client: UpdateClient, launcher: GameLauncher, watchdog: SessionWatchdog) -> bool:
	client.image_recovery_error = false
	var native: bool = watchdog != null and watchdog.configured()
	var arguments: PackedStringArray = PackedStringArray()
	if native:
		arguments = ["--mods", "--user-data", str(launcher.options.get("--user-data", "")),
			"--game-root", str(launcher.options.get("--eawr-game-root", ""))]
	var image: String = image_of(client)
	var pending: Dictionary = UpdateJsonFile.read(UpdateAppImage.pending_path(image))
	var command: PackedStringArray = UpdateAppImage.watchdog_arguments(OS.get_process_id(), image, str(pending.get("id", "")), arguments)
	if (launcher.handoff_update("/bin/sh", command) if native else UpdateApply.start_shell(command) > 0):
		return true
	if not UpdateAppImage.restore(image):
		client.image_recovery_error = true
		push_error("eawr-updater: could not restore the previous AppImage")
	elif DirAccess.rename_absolute(UpdateAppImage.pending_path(image), image + ".update-failed") != OK:
		push_error("eawr-updater: could not record the failed AppImage handoff")
	return false

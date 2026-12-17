extends TestCase
## Linux AppImage self-update: platform asset selection, the Linux manifest, the verified swap with rollback and
## the restart watchdog. The pure logic runs on every OS; the shell watchdog runs only where /bin/sh exists (Linux).

const IMAGE_BYTES: String = "AppImage bytes of version two"


func test_stage_panel_platforms() -> void:
	var base: String = UpdateFixture.temp_dir("panel-staging")
	var store: UpdateStore = UpdateStore.new(base.path_join("updates"))
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(base.path_join("settings.json")), store, UpdateDownload.new())
	client.add_child(client.download)
	client.manifest = {"version": "0.3.2"}
	client.candidate = {"version": "0.3.2", "folder": "0.3.2"}
	DirAccess.make_dir_recursive_absolute(store.version_dir("0.3.2"))
	store.mark_verified("0.3.2", "m")
	check(UpdatePanelHelpers.is_staged(client), "Windows uses its verified folder")
	client.force_linux = true
	check(not UpdatePanelHelpers.is_staged(client), "Linux ignores a verified Windows folder")
	client.staged_image = base.path_join("download.part")
	check(UpdatePanelHelpers.is_staged(client), "Linux uses the staged image")
	client.force_linux = false
	DirAccess.remove_absolute(store.version_dir("0.3.2").path_join(UpdateStore.VERIFIED))
	check(not UpdatePanelHelpers.is_staged(client), "Windows ignores the Linux staged image")
	client.free()


func _header() -> Dictionary:
	return {"schema": 1, "project": "eaw-revised", "tag": "v0.3.2", "version": "0.3.2", "channel": "stable",
		"build_id": "a".repeat(40), "min_updater": 1, "platform": "linux-x64", "signature": "", "notes": "",
		"archive": {"name": "eaw-revised-v0.3.2-x86_64.AppImage", "size": IMAGE_BYTES.length(), "sha256": IMAGE_BYTES.sha256_text()}}


func _release(assets: Array) -> String:
	var list: Array = []
	for name: String in assets:
		list.append({"name": name, "browser_download_url": "https://github.com/EaW-Revised/EaW-Revised/releases/download/v0.3.2/" + name})
	return JSON.stringify([{"tag_name": "v0.3.2", "draft": false, "prerelease": false, "body": "", "assets": list}])


func test_platform_blocker_follows_appimage() -> void:
	check_equal(UpdateRules.blocker_for("Windows", ""), "", "Windows installs updates")
	check_equal(UpdateRules.blocker_for("Linux", "/data/p/EAWR.AppImage"), "", "a running AppImage updates itself")
	check_equal(UpdateRules.blocker_for("Linux", ""), UpdateRules.LINUX_UPDATES, "the plain zip has nothing to replace")
	check_equal(UpdateRules.blocker_for("macOS", "/x.AppImage"), UpdateRules.MACOS_UPDATES, "a Mac downloads the new app")
	check(UpdateAppImage.extraction_requested("1", ""), "environment requests extraction")
	check(UpdateAppImage.extraction_requested("", "/tmp/appimage_extracted_abc"), "runtime extracted by command-line flag")
	check(not UpdateAppImage.extraction_requested("", "/tmp/.mount_EAWR"), "mounted AppImage uses the normal path")


func test_each_platform_reads_only_its_own_manifest() -> void:
	var both: String = _release(["update-manifest.json", "update-manifest-linux.json", "x.zip", "x.AppImage"])
	var windows: Dictionary = UpdateFeed.choose(both, "stable", "0.3.1", "", false, false, "Windows")
	var linux: Dictionary = UpdateFeed.choose(both, "stable", "0.3.1", "", false, false, "Linux")
	check(str(UpdateData.dict(windows["candidate"])["manifest_url"]).ends_with("/update-manifest.json"), "Windows keeps update-manifest.json")
	check(str(UpdateData.dict(linux["candidate"])["manifest_url"]).ends_with("/update-manifest-linux.json"), "Linux reads the sidecar")
	var windows_only: String = _release(["update-manifest.json", "x.zip"])
	check(not UpdateData.flag(UpdateFeed.choose(windows_only, "stable", "0.3.1", "", false, false, "Linux")["ok"]), "no Linux sidecar: Linux does not fall back to the Windows manifest")
	check(UpdateData.flag(UpdateFeed.choose(windows_only, "stable", "0.3.1", "", false, false, "Windows")["ok"]), "a release without the sidecar is unchanged for Windows")


func test_private_kits_use_the_same_selection() -> void:
	var kit: Array = [{"tag_name": "kit-0.3.6-kit.1", "draft": false, "published_at": "2026-12-05T00:00:00Z", "body": "", "assets": [
		{"name": "update-manifest-linux.json", "url": "https://api.github.com/repos/o/r/releases/assets/1"}]}]
	var linux: Dictionary = UpdateFeed.choose_private(JSON.stringify(kit), "0.3.5", false, "Linux")
	check_equal(UpdateData.list(linux["kits"]).size(), 1, "Linux lists a kit that has the sidecar")
	check_equal(UpdateData.list(UpdateFeed.choose_private(JSON.stringify(kit), "0.3.5", false, "Windows")["kits"]).size(), 0, "Windows ignores a kit without its manifest")


func test_linux_manifest_parse_and_refusals() -> void:
	var good: Dictionary = UpdateManifest.parse_image(JSON.stringify(_header()), "v0.3.2", "stable")
	check(UpdateData.flag(good["ok"]), "valid sidecar: " + str(good["error"]))
	check(UpdateData.flag(UpdateData.dict(good["manifest"])["image"]), "marked as an image manifest")
	var cases: Array = [["platform", "windows-x64"], ["signature", "x"], ["tag", "v0.3.3"]]
	for row: Array in cases:
		var data: Dictionary = _header()
		data[str(row[0])] = row[1]
		check(not UpdateData.flag(UpdateManifest.parse_image(JSON.stringify(data), "v0.3.2", "stable")["ok"]), "refused: " + str(row[0]))
	var zipped: Dictionary = _header()
	UpdateData.dict(zipped["archive"])["name"] = "a.zip"
	check(not UpdateData.flag(UpdateManifest.parse_image(JSON.stringify(zipped))["ok"]), "an image must be an .AppImage")
	var listed: Dictionary = _header()
	listed["files"] = []
	check(not UpdateData.flag(UpdateManifest.parse_image(JSON.stringify(listed))["ok"]), "no file list")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(_header()))["ok"]), "the Windows parser refuses the sidecar")


func _folder(name: String) -> Dictionary:
	var base: String = UpdateFixture.temp_dir(name)
	var image: String = base.path_join("EAWR.AppImage")
	var file: FileAccess = FileAccess.open(image, FileAccess.WRITE)
	file.store_string("old image")
	file.close()
	var staged: String = UpdateAppImage.part_path(image, "0.3.2")
	file = FileAccess.open(staged, FileAccess.WRITE)
	file.store_string(IMAGE_BYTES)
	file.close()
	return {"base": base, "image": image, "staged": staged}


func test_swap_verifies_then_keeps_the_old_image() -> void:
	var fixture: Dictionary = _folder("appimage-swap")
	var image: String = str(fixture["image"])
	var error: String = UpdateAppImage.swap(image, str(fixture["staged"]), IMAGE_BYTES.length(), IMAGE_BYTES.sha256_text())
	check_equal(error, "", "swap succeeds")
	check_equal(FileAccess.get_file_as_string(image), IMAGE_BYTES, "the new image is in place")
	check_equal(FileAccess.get_file_as_string(UpdateAppImage.previous_path(image)), "old image", "the old image is kept")
	check(UpdateAppImage.restore(image), "restore")
	check_equal(FileAccess.get_file_as_string(image), "old image", "the old image is back")


func test_bad_download_never_touches_the_old_image() -> void:
	var fixture: Dictionary = _folder("appimage-bad")
	var image: String = str(fixture["image"])
	check(not UpdateAppImage.swap(image, str(fixture["staged"]), IMAGE_BYTES.length(), "0".repeat(64)).is_empty(), "wrong hash refused")
	check(not UpdateAppImage.swap(image, str(fixture["staged"]), IMAGE_BYTES.length() + 1, IMAGE_BYTES.sha256_text()).is_empty(), "wrong size refused")
	check(not UpdateAppImage.swap(image, str(fixture["base"]).path_join("missing"), 1, "0".repeat(64)).is_empty(), "missing file refused")
	check(not UpdateAppImage.swap(image, "/elsewhere/" + str(fixture["staged"]).get_file(), 1, "0".repeat(64)).is_empty(), "a file in another folder is refused")
	check_equal(FileAccess.get_file_as_string(image), "old image", "the old image is untouched")
	check(not FileAccess.file_exists(UpdateAppImage.previous_path(image)), "no previous file created")


func test_watchdog_arguments_keep_values_out_of_the_script() -> void:
	var command: PackedStringArray = UpdateAppImage.watchdog_arguments(42, "/data/a b/EAWR.AppImage", "1234", PackedStringArray(["--mods"]))
	check_equal(command[0], "-c", "sh -c")
	check_equal(command[1], UpdateAppImage.WATCHDOG, "the script text is constant")
	check(not command[1].contains("a b"), "paths are positional parameters")
	check_equal(command.slice(3), PackedStringArray(["42", "/data/a b/EAWR.AppImage", "/data/a b/EAWR.AppImage.previous", "/data/a b/EAWR.AppImage.confirm-1234", "40", "1234", "/data/a b/EAWR.AppImage.update-pending", "/data/a b/EAWR.AppImage.update-active", "0", "--mods"]), "positional values")


## Linux only: a new image that never confirms is rolled back; one that confirms drops the old image.
func test_watchdog_rolls_back_and_confirms() -> void:
	if OS.get_name() != "Linux" and OS.get_name() != "LinuxBSD":
		return
	var base: String = UpdateFixture.temp_dir("appimage-watchdog")
	var image: String = base.path_join("with space").path_join("EAWR.AppImage")
	DirAccess.make_dir_recursive_absolute(image.get_base_dir())
	var previous: String = UpdateAppImage.previous_path(image)
	var marker: String = base.path_join("started")
	var confirm: String = UpdateAppImage.confirm_path(image, "1234")
	var pending: String = UpdateAppImage.pending_path(image)
	var active: String = UpdateAppImage.active_path(image)
	# Failure: the new image exits at once without confirming; the old image (which records a start) is restored.
	_script(image, "#!/bin/sh\nexit 1\n")
	_script(previous, "#!/bin/sh\necho old >> '%s'\n" % marker)
	UpdateJsonFile.write(pending, {"id": "1234"})
	UpdateApply.run_shell(PackedStringArray(["-c", UpdateAppImage.WATCHDOG, "eawr-update", "99999999", image, previous, confirm, "5", "1234", pending, active, "0"]))
	OS.delay_msec(500)
	check(not FileAccess.file_exists(previous), "rolled back: previous moved over the image")
	check(FileAccess.file_exists(marker), "rolled back: the old image was started again")
	# Success: the new image writes the confirmation; the old one is deleted.
	_script(previous, "#!/bin/sh\nexit 0\n")
	_script(image, "#!/bin/sh\necho $$ > '%s'\nsleep 3\n" % confirm)
	UpdateJsonFile.write(pending, {"id": "1234", "channel": "private"})
	UpdateApply.run_shell(PackedStringArray(["-c", UpdateAppImage.WATCHDOG, "eawr-update", "99999999", image, previous, confirm, "10", "1234", pending, active, "0"]))
	check(not FileAccess.file_exists(previous), "confirmed: the old image is dropped")
	check(FileAccess.file_exists(image), "confirmed: the new image stays")
	check_equal(str(UpdateJsonFile.read(active).get("channel", "")), "private", "confirmed identity is persisted")
	# Extraction mode is passed to the replacement independently of the watchdog's environment.
	_script(previous, "#!/bin/sh\nexit 0\n")
	_script(image, "#!/bin/sh\n[ \"$APPIMAGE_EXTRACT_AND_RUN\" = 1 ] || exit 8\necho $$ > '%s'\nsleep 3\n" % confirm)
	UpdateJsonFile.write(pending, {"id": "1234", "channel": "preview"})
	UpdateApply.run_shell(PackedStringArray(["-c", UpdateAppImage.WATCHDOG, "eawr-update", "99999999", image, previous, confirm, "10", "1234", pending, active, "1"]))
	check_equal(str(UpdateJsonFile.read(active).get("channel", "")), "preview", "extracted replacement confirms")
	# A stale marker and an unrelated process ID cannot confirm this handoff.
	_script(previous, "#!/bin/sh\nexit 0\n")
	_script(image, "#!/bin/sh\nsleep 3\nexit 1\n")
	var stale: FileAccess = FileAccess.open(confirm, FileAccess.WRITE)
	stale.store_string("1")
	stale.close()
	var other: int = UpdateApply.start_shell(PackedStringArray(["-c", "sleep 1; echo $$ > \"$1\"", "other-manager", confirm]))
	check(other > 0, "second process started")
	UpdateJsonFile.write(pending, {"id": "another", "channel": "stable"})
	UpdateApply.run_shell(PackedStringArray(["-c", UpdateAppImage.WATCHDOG, "eawr-update", "99999999", image, previous, confirm, "4", "another", pending, active, "0"]))
	check_equal(str(UpdateJsonFile.read(active).get("channel", "")), "preview", "unrelated confirmation leaves prior identity")


func test_interrupted_swap_recovers_and_preserves_identity() -> void:
	var fixture: Dictionary = _folder("appimage-recovery")
	var image: String = str(fixture["image"])
	UpdateJsonFile.write(UpdateAppImage.active_path(image), {"channel": "private"})
	UpdateJsonFile.write(UpdateAppImage.pending_path(image), {"id": "abc", "owner": 0, "channel": "stable"})
	check_equal(UpdateAppImage.swap(image, str(fixture["staged"]), IMAGE_BYTES.length(), IMAGE_BYTES.sha256_text()), "", "swap")
	check_equal(UpdateAppImage.recover(image), "", "recovery succeeds")
	check_equal(FileAccess.get_file_as_string(image), "old image", "old image restored")
	check_equal(str(UpdateJsonFile.read(UpdateAppImage.active_path(image)).get("channel", "")), "private", "old identity remains")
	check(not FileAccess.file_exists(UpdateAppImage.pending_path(image)), "pending handoff removed")


func test_other_manager_cannot_recover_live_handoff() -> void:
	var fixture: Dictionary = _folder("appimage-concurrent")
	var image: String = str(fixture["image"])
	UpdateJsonFile.write(UpdateAppImage.pending_path(image), {"id": "abc", "owner": OS.get_process_id()})
	check_equal(UpdateAppImage.swap(image, str(fixture["staged"]), IMAGE_BYTES.length(), IMAGE_BYTES.sha256_text()), "", "swap")
	check_equal(UpdateAppImage.recover(image), "", "live handoff is left alone")
	check_equal(FileAccess.get_file_as_string(image), IMAGE_BYTES, "second manager does not restore the image")
	check(FileAccess.file_exists(UpdateAppImage.previous_path(image)), "recovery copy remains")


func test_interrupted_copy_does_not_replace_the_original() -> void:
	var fixture: Dictionary = _folder("appimage-copy-interrupted")
	var image: String = str(fixture["image"])
	UpdateJsonFile.write(UpdateAppImage.pending_path(image), {"id": "abc", "owner": 0, "phase": "preparing"})
	var partial: FileAccess = FileAccess.open(UpdateAppImage.previous_path(image), FileAccess.WRITE)
	partial.store_string("partial copy")
	partial.close()
	check_equal(UpdateAppImage.recover(image), "", "interrupted copy is cleaned")
	check_equal(FileAccess.get_file_as_string(image), "old image", "incomplete copy never replaces the original")


func test_highest_and_kit_identity_follow_confirmed_image() -> void:
	var fixture: Dictionary = _folder("appimage-identity")
	var base: String = str(fixture["base"])
	var image: String = str(fixture["image"])
	var store: UpdateStore = UpdateStore.new(base.path_join("updates"))
	DirAccess.make_dir_recursive_absolute(store.root)
	store.write_state({"highest": {"stable": "0.3.1"}})
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(base.path_join("settings.json")), store, download)
	client.add_child(download)
	client.force_linux = true
	client.image_override = image
	client.staged_image = str(fixture["staged"])
	client.manifest = _header()
	if UpdateRules.is_linux_name(OS.get_name()):
		_script(client.staged_image, "#!/bin/sh\necho EAWR_SELF_CHECK_OK\n")
		var archive: Dictionary = client.manifest["archive"]
		archive["size"] = FileAccess.get_file_as_bytes(client.staged_image).size()
		archive["sha256"] = FileAccess.get_sha256(client.staged_image)
	check(UpdateData.flag(UpdateImageFlow.activate(client, "0.3.2")["ok"]), "image activated")
	UpdateImageFlow.record_confirmed(client)
	check_equal(str(UpdateData.dict(store.read_state().get("highest", {})).get("stable", "")), "0.3.1", "pending version is not recorded")
	UpdateJsonFile.write(UpdateAppImage.active_path(image), {"channel": "private", "version": "kit-0.3.2-kit.1"})
	check(client.on_kit(), "confirmed private image is a kit")
	check(not UpdateGuard.leave_reason(client.on_kit()).is_empty(), "leaving a private image asks")
	UpdateJsonFile.write(UpdateAppImage.active_path(image), {"channel": "stable", "version": "0.3.2"})
	UpdateImageFlow.record_confirmed(client)
	check_equal(str(UpdateData.dict(store.read_state().get("highest", {})).get("stable", "")), "0.3.2", "confirmed version is recorded")
	check(not client.on_kit(), "confirmed public image leaves the kit")
	client.settings.set_channel("preview")
	UpdateJsonFile.write(UpdateAppImage.active_path(image), {"channel": "stable", "version": "0.3.3"})
	UpdateImageFlow.record_confirmed(client)
	var recorded: Dictionary = UpdateData.dict(store.read_state().get("highest", {}))
	check_equal(str(recorded.get("preview", "")), "0.3.3", "a stable image taken on Preview counts for Preview")
	check_equal(str(recorded.get("stable", "")), "0.3.3", "and for Stable")
	client.free()


func test_exiting_image_is_rejected_before_swap() -> void:
	if not UpdateRules.is_linux_name(OS.get_name()):
		return
	var fixture: Dictionary = _folder("appimage-self-check")
	var staged: String = str(fixture["staged"])
	_script(staged, "#!/bin/sh\necho diagnostic >&2\nexit 7\n")
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(str(fixture["base"]).path_join("settings.json")), UpdateStore.new(str(fixture["base"]).path_join("updates")), UpdateDownload.new())
	DirAccess.make_dir_recursive_absolute(client.store.root)
	client.force_linux = true
	client.image_override = str(fixture["image"])
	client.staged_image = staged
	client.manifest = _header()
	var archive: Dictionary = client.manifest["archive"]
	archive["size"] = FileAccess.get_file_as_bytes(staged).size()
	archive["sha256"] = FileAccess.get_sha256(staged)
	var failed: Dictionary = UpdateImageFlow.activate(client, "0.3.2")
	check(not UpdateData.flag(failed["ok"]), "unstarted image rejected")
	check(str(failed.get("error", "")).contains("exit code 7"), "panel reason is specific")
	check_equal(FileAccess.get_file_as_string(client.image_override), "old image", "old image untouched")
	check(not FileAccess.file_exists(staged), "failed image removed")
	var journal: Dictionary = UpdateData.dict(client.store.read_state().get("journal", {}))
	check_equal(str(journal.get("reason", "")), "exit code 7", "failure reason recorded")
	check_equal(str(journal.get("stderr", "")), "diagnostic", "stderr recorded")
	client.download.free()
	client.free()


func test_self_check_reports_missing_marker_timeout_and_redacts_paths() -> void:
	if not UpdateRules.is_linux_name(OS.get_name()):
		return
	var fixture: Dictionary = _folder("self-check-diagnostics")
	var staged: String = str(fixture["staged"])
	_script(staged, "#!/bin/sh\necho '/synthetic/private/file' >&2\nexit 0\n")
	var missing: Dictionary = UpdateApply.check_image(staged, 2)
	check_equal(str(missing.get("reason", "")), "missing marker", "missing marker distinguished")
	check_equal(str(missing.get("stderr", "")), "[path redacted]", "path is not recorded")
	_script(staged, "#!/bin/sh\nsleep 4\n")
	var timed_out: Dictionary = UpdateApply.check_image(staged, 1)
	check_equal(str(timed_out.get("reason", "")), "timeout", "timeout distinguished")


func test_self_check_uses_a_disposable_user_directory() -> void:
	if not UpdateRules.is_linux_name(OS.get_name()):
		return
	var fixture: Dictionary = _folder("self-check-sandbox")
	var staged: String = str(fixture["staged"])
	_script(staged, "#!/bin/sh\necho private > \"$XDG_DATA_HOME/eawr-sandbox-probe\"\necho EAWR_SELF_CHECK_OK\n")
	var real_probe: String = OS.get_environment("XDG_DATA_HOME").path_join("eawr-sandbox-probe")
	check(not FileAccess.file_exists(real_probe), "probe absent before self-check")
	var result: Dictionary = UpdateAppImage.self_check(staged)
	check(UpdateData.flag(result.get("ok", false)), "self-check succeeds")
	check(not FileAccess.file_exists(real_probe), "self-check did not write in the original data directory")


func test_extraction_mode_reaches_self_check() -> void:
	if not UpdateRules.is_linux_name(OS.get_name()):
		return
	var staged: String = str(_folder("self-check-extract")["staged"])
	_script(staged, "#!/bin/sh\n[ \"$APPIMAGE_EXTRACT_AND_RUN\" = 1 ] || exit 8\necho EAWR_SELF_CHECK_OK\n")
	var prior: String = OS.get_environment("APPIMAGE_EXTRACT_AND_RUN")
	OS.unset_environment("APPIMAGE_EXTRACT_AND_RUN")
	check(not UpdateData.flag(UpdateApply.check_image(staged, 2, false)["ok"]), "normal launch does not request extraction")
	check(UpdateData.flag(UpdateApply.check_image(staged, 2, true)["ok"]), "extracted launch requests extraction")
	if not prior.is_empty():
		OS.set_environment("APPIMAGE_EXTRACT_AND_RUN", prior)


func _script(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	FileAccess.set_unix_permissions(path, UpdateAppImage.EXECUTABLE_MODE)

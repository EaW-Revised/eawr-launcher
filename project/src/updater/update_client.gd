class_name UpdateClient
extends Node
## Check, download, verify, stage and activate a release. Every step is a coroutine that returns
## {"ok": bool, "error": String, ...} and never throws; a failed step leaves the selected version unchanged.
## Nothing here runs while the "updates" setting is off.

signal status_changed(text: String)

const LISTING_URL: String = "https://api.github.com/repos/EaW-Revised/EaW-Revised/releases?per_page=30"
const STARTUP_TIMEOUT_MSEC: int = 5000

var settings: UpdateSettings
var store: UpdateStore
var download: UpdateDownload
## Checks and extracts a downloaded archive on a worker thread (progress, Cancel).
var stager: UpdateStageRunner = UpdateStageRunner.new()
var installed_version: String = "0.0.0"
var listing_url: String = LISTING_URL
var retry_delays: Array[float] = [2.0, 8.0, 30.0]
## The newest release this check found (empty when none) and its parsed manifest.
var candidate: Dictionary = {}
var manifest: Dictionary = {}
## Private channel: the kits the last check listed (newest first), and the folder name the running launcher lives in.
var kits: Array[Dictionary] = []
var running_folder: String = ""
var blocker: String = ""  ## Why this install cannot update ("" = it can). UpdateHome.
var legacy_root: String = ""  ## The pre-0.2.7 shared store ("" = none on this OS).
## Tests point the private listing at the local fake server; otherwise it is built from the saved repository.
var private_listing_override: String = ""
var force_linux: bool = false
var image_override: String = ""
var staged_image: String = ""
var image_recovery_error: bool = false

## Check now with automatic checks off lets this session check, download and install on request.
var manual_while_off: bool = false

var _manifest_sha256: String = ""
## The folder the player already said yes to (a kit older than the installed version, a public build over a kit).
var _confirmed: String = ""
var _checking: bool = false
var _quiet_check: bool = false
func _init(update_settings: UpdateSettings, update_store: UpdateStore, update_download: UpdateDownload) -> void:
	settings = update_settings
	store = update_store
	download = update_download
	stager.progressed.connect(func(fraction: float) -> void: _say("Verifying files... %d%%" % int(fraction * 100.0)))
func _ready() -> void:
	if download.get_parent() == null:
		add_child(download)
func _allowed() -> bool:
	return settings.enabled() or manual_while_off


## Looks for a newer release of the chosen channel. `manual` skips the 12 hour spacing of automatic checks.
func check(manual: bool, now: int = 0) -> Dictionary:
	if not blocker.is_empty(): return _fail(blocker)
	if not _allowed():
		return _fail("Updates are off.")
	var stamp: int = now if now > 0 else int(Time.get_unix_time_from_system())
	if _checking:
		return {"ok": true, "error": "", "update": false, "skipped": true}
	var retry_until: int = settings.retry_until(stamp)
	if stamp < retry_until:
		if manual:
			return _fail("GitHub asked us to wait. Try again in %d s." % (retry_until - stamp))
		return {"ok": true, "error": "", "update": false, "skipped": true}
	# A known pending update is never hidden by the spacing (a 304 revalidation of the listing is cheap).
	if UpdateNotice.spacing_skips(settings, installed_version, manual, stamp):
		return {"ok": true, "error": "", "update": false, "skipped": true}
	_checking = true
	_quiet_check = not manual
	var previous_deadline: int = download.deadline_msec
	if not manual:
		download.deadline_msec = Time.get_ticks_msec() + STARTUP_TIMEOUT_MSEC
	var result: Dictionary = await _check_listing(stamp)
	download.deadline_msec = previous_deadline
	_quiet_check = false
	_checking = false
	if not _allowed():
		candidate = {}
		manifest = {}
		return {"ok": true, "error": "", "update": false, "skipped": true}
	if not manual and result.get("update") == true:
		_say("Version %s is available." % candidate["version"])
	elif not manual and result.get("ok") != true:
		status_changed.emit(UpdateNotice.FAILED_TEXT)
	return result


## The manifest's notes, or the release body when the manifest has none.
func release_notes() -> String:
	return UpdateNotice.notes(manifest, candidate)

func _check_listing(stamp: int) -> Dictionary:
	candidate = {}
	manifest = {}
	kits = []
	_confirmed = ""
	if settings.channel() == "private":
		return await _check_private(stamp)
	_say("Checking for updates...")
	var headers: PackedStringArray = PackedStringArray()
	if not store.listing_etag().is_empty() and FileAccess.file_exists(_listing_cache()):
		headers.append("If-None-Match: " + store.listing_etag())
	var answer: Dictionary = await download.get_bytes(listing_url, headers, UpdateFeed.MAX_BYTES)
	if not _allowed():
		return {"ok": true, "error": "", "update": false, "skipped": true}
	var text: String = ""
	if UpdateData.integer(answer["status"]) == 304:
		text = FileAccess.get_file_as_string(_listing_cache())
	elif not answer["ok"]:
		_record_backoff(answer, stamp)
		return _network_fail(answer)
	else:
		text = UpdateData.bytes(answer["body"]).get_string_from_utf8()
	var etag: String = str(UpdateData.dict(answer["headers"]).get("etag", store.listing_etag()))
	settings.record_check(stamp, etag)
	var highest: String = str(_highest().get(settings.channel(), ""))
	var chosen: Dictionary = UpdateFeed.choose(text, settings.channel(), installed_version, highest, download.allow_loopback,
		not highest.is_empty() and store.is_verified(highest), UpdateImageFlow.os_name(self))
	if not chosen["ok"]:
		print("eawr-updater: " + UpdateRules.redact(str(chosen["error"]), settings.private_token()))
		return _fail("The update list could not be read. Please try again.")
	if UpdateData.integer(answer["status"]) != 304:
		_write_text(_listing_cache(), text)
	store.set_listing_etag(etag)
	if not chosen["update"]:
		settings.set_available_version("")
		_say("You have the latest version.")
		return {"ok": true, "error": "", "update": false}
	return await _load_manifest(UpdateData.dict(chosen["candidate"]), stamp)

func _load_manifest(release: Dictionary, stamp: int) -> Dictionary:
	var private: bool = UpdateData.flag(release.get("private"))
	var answer: Dictionary = await download.get_bytes(str(release["manifest_url"]), _asset_headers(private),
		UpdateManifest.MAX_BYTES, _token_for(private))
	if not _allowed():
		return {"ok": true, "error": "", "update": false, "skipped": true}
	if not answer["ok"]:
		_record_backoff(answer, stamp)
		return _network_fail(answer)
	var body: String = UpdateData.bytes(answer["body"]).get_string_from_utf8()
	var parsed: Dictionary = UpdateImageFlow.parse(self, body, str(release["tag"]))
	if not parsed["ok"]:
		print("eawr-updater: " + UpdateRules.redact(str(parsed["error"]), settings.private_token()))
		return _fail("The update information could not be read. Please try again.")
	var data: Dictionary = parsed["manifest"]
	var archive_name: String = str(UpdateData.dict(data["archive"])["name"])
	if not UpdateData.dict(release["assets"]).has(archive_name):
		return _fail("The release does not contain the archive its manifest names.")
	candidate = release
	manifest = data
	if not private:
		settings.set_available_version(str(release["version"]))
	_manifest_sha256 = body.sha256_text()
	_say("%s %s is available." % ["Private test kit" if private else "Version", release["version"]])
	return {"ok": true, "error": "", "update": true}


## Downloads the archive (resuming a partial file), verifies it and every file in it, and leaves a verified
## folder in versions/. Does not switch. Free space is checked before anything is written.
func fetch_and_stage(confirmed: bool = false) -> Dictionary:
	if manifest.is_empty() or not _allowed():
		return _fail("There is no update to download.")
	var reason: String = confirm_reason()
	if not reason.is_empty() and not confirmed:
		return {"ok": false, "error": reason, "confirm": reason, "update": false}
	var version: String = folder_name()
	if confirmed and not reason.is_empty():
		_confirmed = version
	if UpdateImageFlow.active(self): return await UpdateImageFlow.fetch(self, version)
	DirAccess.make_dir_recursive_absolute(store.staging_dir())
	DirAccess.make_dir_recursive_absolute(store.versions_dir())
	if store.is_verified(version):
		return {"ok": true, "error": "", "version": version}
	var space: Dictionary = _check_space()
	if not space["ok"]:
		return space
	var archive: Dictionary = manifest["archive"]
	var part: String = store.staging_dir().path_join(str(archive["name"]) + ".part")
	var url: String = str(UpdateData.dict(candidate["assets"])[str(archive["name"])])
	var got: Dictionary = await _download_with_retries(url, part, UpdateData.integer(archive["size"]), str(archive["sha256"]))
	if not _allowed():
		return _fail("Updates are off.")
	if not got["ok"]:
		return got
	var archive_path: String = str(got.get("path", part))
	var target: String = store.version_dir(version) + ".new"
	var staged: Dictionary = await stager.stage(archive_path, manifest, target, _allowed)
	if UpdateData.flag(staged.get("archive_bad")) and UpdateData.flag(got.get("resumed")) and _allowed():
		# A resumed file that fails its hash may have joined wrong pieces: start once from zero.
		DirAccess.remove_absolute(part)
		got = await _download_with_retries(url, part, UpdateData.integer(archive["size"]), str(archive["sha256"]))
		if not got["ok"]:
			return got
		archive_path = str(got.get("path", part))
		staged = await stager.stage(archive_path, manifest, target, _allowed)
	if not _allowed():
		UpdateStore.remove_tree(target)
		return _fail("Updates are off.")
	if UpdateData.flag(staged.get("cancelled")):
		return _fail("The update was cancelled. Nothing was changed.")
	if not staged["ok"]:
		if UpdateData.flag(staged.get("archive_bad")):
			DirAccess.remove_absolute(part)
			DirAccess.remove_absolute(part + ".json")
		print("eawr-updater: " + UpdateRules.redact(str(staged["error"]), settings.private_token()))
		return _fail("The update files could not be verified. Please try again.")
	var placed: String = UpdateStageRunner.put_in_place(store, version, _manifest_sha256)
	if not placed.is_empty():
		print("eawr-updater: " + UpdateRules.redact(placed, settings.private_token()))
		return _fail("The new version could not be prepared. Please try again.")
	DirAccess.remove_absolute(part)
	DirAccess.remove_absolute(part + ".next")
	DirAccess.remove_absolute(part + ".json")
	_say("Version %s is ready to install." % version)
	return {"ok": true, "error": "", "version": version}


## Switches to the staged version. The caller must have confirmed that no game or manager is running.
func activate(confirmed: bool = false) -> Dictionary:
	if manifest.is_empty():
		return _fail("There is no update to install.")
	var reason: String = confirm_reason()
	if not reason.is_empty() and not confirmed:
		return {"ok": false, "error": reason, "confirm": reason, "update": false}
	var version: String = folder_name()
	if confirmed and not reason.is_empty():
		_confirmed = version
	if UpdateImageFlow.active(self): return UpdateImageFlow.activate(self, version)
	if not store.activate(version, str(manifest["build_id"])):
		return _fail("The new version could not be selected; the current version is unchanged.")
	if settings.channel() != "private":
		var state: Dictionary = store.read_state()
		var highest: Dictionary = _highest()
		highest[settings.channel()] = version
		state["highest"] = highest
		store.write_state(state)
	return {"ok": true, "error": "", "version": version}


## The folder (and pointer name) of the candidate: its version, or for a private kit its whole tag.
func folder_name() -> String:
	return str(candidate.get("folder", manifest.get("version", "")))


## True while the selected or running version is a private kit.
func on_kit() -> bool:
	return UpdateRules.is_kit_name(str(store.read_pointer("current.json").get("version", ""))) \
		or UpdateRules.is_kit_name(running_folder) \
		or (UpdateImageFlow.active(self) and str(UpdateJsonFile.read(UpdateAppImage.active_path(UpdateImageFlow.image_of(self))).get("channel", "")) == "private")


## Why the candidate needs an explicit yes (a kit older than the installed version, or a public build replacing a
## kit), or "".
func confirm_reason() -> String:
	if not _confirmed.is_empty() and _confirmed == folder_name():
		return ""
	return UpdateGuard.confirm_reason(candidate, installed_version, on_kit())


## Why leaving the Private channel needs an explicit yes, or "".
func leave_reason() -> String:
	return UpdateGuard.leave_reason(on_kit())


## Private channel: look at another listed kit instead of the newest one.
func select_kit(tag: String) -> Dictionary:
	for kit: Dictionary in kits:
		if str(kit["tag"]) == tag:
			manifest = {}
			candidate = {}
			return await _load_manifest(kit, int(Time.get_unix_time_from_system()))
	return _fail("That test kit is not in the list.")


func _check_private(stamp: int) -> Dictionary:
	_say("Checking for private test kits...")
	var headers: PackedStringArray = PackedStringArray(["Accept: application/vnd.github+json", "X-GitHub-Api-Version: 2022-11-28"])
	var url: String = private_listing_override if not private_listing_override.is_empty() \
		else "https://api.github.com/repos/%s/releases?per_page=30" % settings.private_repo()
	var answer: Dictionary = await download.get_bytes(url, headers, UpdateFeed.MAX_BYTES, settings.private_token())
	if not _allowed():
		return {"ok": true, "error": "", "update": false, "skipped": true}
	if not answer["ok"]:
		_record_backoff(answer, stamp)
		var status: int = UpdateData.integer(answer["status"])
		if status == 401 or status == 404:
			return _fail("GitHub did not accept the saved repository and token (the token may have expired or been revoked).")
		return _network_fail(answer)
	settings.record_check(stamp, settings.etag())
	var chosen: Dictionary = UpdateFeed.choose_private(UpdateData.bytes(answer["body"]).get_string_from_utf8(),
		installed_version, download.allow_loopback, UpdateImageFlow.os_name(self))
	if not chosen["ok"]:
		print("eawr-updater: " + UpdateRules.redact(str(chosen["error"]), settings.private_token()))
		return _fail("The update list could not be read. Please try again.")
	for kit: Variant in UpdateData.list(chosen["kits"]):
		kits.append(UpdateData.dict(kit))
	if kits.is_empty():
		_say("No private test kits are published.")
		return {"ok": true, "error": "", "update": false}
	return await _load_manifest(kits[0], stamp)


func _asset_headers(private: bool) -> PackedStringArray:
	return PackedStringArray(["Accept: application/octet-stream"]) if private else PackedStringArray()


func _token_for(private: bool) -> String:
	return settings.private_token() if private else ""


func _download_with_retries(url: String, part: String, size: int, sha256: String) -> Dictionary:
	var last: Dictionary = {}
	for attempt: int in retry_delays.size() + 1:
		if not _allowed():
			return _fail("Updates are off.")
		_say("Downloading...")
		var private: bool = UpdateData.flag(candidate.get("private"))
		last = await download.download_archive(url, part, size, sha256, _token_for(private),
			"application/octet-stream" if private else "")
		if last["ok"]:
			return last
		if UpdateData.flag(last.get("refused")) or UpdateData.flag(last.get("cancelled")):
			break
		var status: int = UpdateData.integer(last["status"])
		if status >= 400 and status < 500 and status != 408 and status != 429 and status != 416:
			break
		if attempt < retry_delays.size():
			await get_tree().create_timer(retry_delays[attempt]).timeout
	return _network_fail(last)


func _check_space() -> Dictionary:
	var archive: Dictionary = manifest["archive"]
	var expanded: float = 0.0
	for entry: Variant in manifest["files"]:
		expanded += UpdateData.number(UpdateData.dict(entry)["size"])
	var needed: float = (UpdateData.number(archive["size"]) + expanded) * 1.1
	DirAccess.make_dir_recursive_absolute(store.root)
	var folder: DirAccess = DirAccess.open(store.root)
	if folder != null and float(folder.get_space_left()) < needed:
		return _fail("There is not enough free disk space (about %d MB needed)." % int(needed / 1048576.0))
	return {"ok": true, "error": ""}


func _highest() -> Dictionary:
	var value: Variant = store.read_state().get("highest")
	return value if value is Dictionary else {}


func _listing_cache() -> String:
	return store.root.path_join("listing.json")


func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()

func _network_fail(answer: Dictionary) -> Dictionary:
	if UpdateData.flag(answer.get("cancelled")):
		return _fail("The update was cancelled. Nothing was changed.")
	if str(answer.get("error", "")).begins_with("archive rename failed"):
		return _fail("The saved download could not be prepared. Please try again.")
	if str(answer.get("error", "")).begins_with("The saved download"):
		return _fail(str(answer["error"]))
	var retry: String = str(UpdateData.dict(answer["headers"]).get("retry-after", ""))
	var wait: int = UpdateData.bounded_header(retry, UpdateSettings.MAX_BACKOFF_SECONDS)
	var extra: String = " Try again in %d s." % wait if wait > 0 else ""
	print("eawr-updater: " + UpdateRules.redact(str(answer.get("error", "")), settings.private_token()))
	return _fail("Could not reach the update server." + extra)

func _record_backoff(answer: Dictionary, stamp: int) -> void:
	var status: int = UpdateData.integer(answer["status"])
	if status != 403 and status != 429:
		return
	var headers: Dictionary = UpdateData.dict(answer["headers"])
	var retry: String = str(headers.get("retry-after", ""))
	var reset: String = str(headers.get("x-ratelimit-reset", ""))
	var delay: int = UpdateData.bounded_header(retry, UpdateSettings.MAX_BACKOFF_SECONDS)
	var reset_stamp: int = UpdateData.bounded_header(reset, stamp + UpdateSettings.MAX_BACKOFF_SECONDS)
	if reset_stamp > stamp:
		delay = maxi(delay, reset_stamp - stamp)
	if delay == 0:
		delay = UpdateSettings.MAX_BACKOFF_SECONDS
	settings.defer_checks_until(stamp + delay, stamp)


func _fail(message: String) -> Dictionary:
	var clean: String = UpdateRules.redact(message, settings.private_token())
	_say(clean)
	return {"ok": false, "error": clean, "update": false}

func _say(text: String) -> void:
	if not _quiet_check:
		status_changed.emit(UpdateRules.redact(text, settings.private_token()))

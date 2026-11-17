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
var installed_version: String = "0.0.0"
var listing_url: String = LISTING_URL
var retry_delays: Array[float] = [2.0, 8.0, 30.0]
## The newest release this check found (empty when none) and its parsed manifest.
var candidate: Dictionary = {}
var manifest: Dictionary = {}

var _manifest_sha256: String = ""
var _checking: bool = false
var _quiet_check: bool = false


func _init(update_settings: UpdateSettings, update_store: UpdateStore, update_download: UpdateDownload) -> void:
	settings = update_settings
	store = update_store
	download = update_download


func _ready() -> void:
	if download.get_parent() == null:
		add_child(download)


## Looks for a newer release of the chosen channel. `manual` skips the 12 hour spacing of automatic checks.
func check(manual: bool, now: int = 0) -> Dictionary:
	if not settings.enabled():
		return _fail("Updates are off.")
	var stamp: int = now if now > 0 else int(Time.get_unix_time_from_system())
	if _checking:
		return {"ok": true, "error": "", "update": false, "skipped": true}
	var retry_until: int = settings.retry_until(stamp)
	if stamp < retry_until:
		if manual:
			return _fail("GitHub asked us to wait. Try again in %d s." % (retry_until - stamp))
		return {"ok": true, "error": "", "update": false, "skipped": true}
	if not manual and not settings.check_due(stamp):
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
	if not settings.enabled():
		candidate = {}
		manifest = {}
		return {"ok": true, "error": "", "update": false, "skipped": true}
	if not manual and result.get("update") == true:
		_say("Version %s is available." % candidate["version"])
	return result


func _check_listing(stamp: int) -> Dictionary:
	candidate = {}
	manifest = {}
	_say("Checking for updates...")
	var headers: PackedStringArray = PackedStringArray()
	if not settings.etag().is_empty() and FileAccess.file_exists(_listing_cache()):
		headers.append("If-None-Match: " + settings.etag())
	var answer: Dictionary = await download.get_bytes(listing_url, headers, UpdateFeed.MAX_BYTES)
	if not settings.enabled():
		return {"ok": true, "error": "", "update": false, "skipped": true}
	var text: String = ""
	if UpdateData.integer(answer["status"]) == 304:
		text = FileAccess.get_file_as_string(_listing_cache())
	elif not answer["ok"]:
		_record_backoff(answer, stamp)
		return _network_fail(answer)
	else:
		text = UpdateData.bytes(answer["body"]).get_string_from_utf8()
	settings.record_check(stamp, str(UpdateData.dict(answer["headers"]).get("etag", settings.etag())))
	var highest: String = str(_highest().get(settings.channel(), ""))
	var chosen: Dictionary = UpdateFeed.choose(text, settings.channel(), installed_version, highest, download.allow_loopback)
	if not chosen["ok"]:
		return _fail(str(chosen["error"]))
	if UpdateData.integer(answer["status"]) != 304:
		_write_text(_listing_cache(), text)
	if not chosen["update"]:
		_say("You have the latest version.")
		return {"ok": true, "error": "", "update": false}
	return await _load_manifest(UpdateData.dict(chosen["candidate"]), stamp)


func _load_manifest(release: Dictionary, stamp: int) -> Dictionary:
	var answer: Dictionary = await download.get_bytes(str(release["manifest_url"]), PackedStringArray(), UpdateManifest.MAX_BYTES)
	if not settings.enabled():
		return {"ok": true, "error": "", "update": false, "skipped": true}
	if not answer["ok"]:
		_record_backoff(answer, stamp)
		return _network_fail(answer)
	var body: String = UpdateData.bytes(answer["body"]).get_string_from_utf8()
	var parsed: Dictionary = UpdateManifest.parse(body, str(release["tag"]), settings.channel())
	if not parsed["ok"]:
		return _fail(str(parsed["error"]))
	var data: Dictionary = parsed["manifest"]
	var archive_name: String = str(UpdateData.dict(data["archive"])["name"])
	if not UpdateData.dict(release["assets"]).has(archive_name):
		return _fail("The release does not contain the archive its manifest names.")
	candidate = release
	manifest = data
	_manifest_sha256 = body.sha256_text()
	_say("Version %s is available." % release["version"])
	return {"ok": true, "error": "", "update": true}


## Downloads the archive (resuming a partial file), verifies it and every file in it, and leaves a verified
## folder in versions/. Does not switch. Free space is checked before anything is written.
func fetch_and_stage() -> Dictionary:
	if manifest.is_empty() or not settings.enabled():
		return _fail("There is no update to download.")
	var version: String = str(manifest["version"])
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
	if not settings.enabled():
		return _fail("Updates are off.")
	if not got["ok"]:
		return got
	var archive_path: String = str(got.get("path", part))
	var checked: Dictionary = UpdateStage.check_archive(archive_path, manifest)
	if not checked["ok"] and UpdateData.flag(got.get("resumed")):
		# A resumed file that fails its hash may have joined wrong pieces: start once from zero.
		DirAccess.remove_absolute(part)
		got = await _download_with_retries(url, part, UpdateData.integer(archive["size"]), str(archive["sha256"]))
		if not got["ok"]:
			return got
		archive_path = str(got.get("path", part))
		checked = UpdateStage.check_archive(archive_path, manifest)
	if not checked["ok"]:
		DirAccess.remove_absolute(part)
		DirAccess.remove_absolute(part + ".json")
		return _fail(str(checked["error"]))
	_say("Verifying files...")
	var folder: String = store.version_dir(version)
	UpdateStore.remove_tree(folder + ".new")
	var staged: Dictionary = UpdateStage.extract_and_verify(archive_path, manifest, folder + ".new")
	if not staged["ok"]:
		return _fail(str(staged["error"]))
	# A crash between the rename and the marker leaves a folder without ".verified": it is never selectable, replace it.
	UpdateStore.remove_tree(folder)
	var renamed: Error = DirAccess.rename_absolute(folder + ".new", folder)
	if renamed != OK:
		UpdateStore.remove_tree(folder + ".new")
		return _fail("The new version could not be put in place (rename Error %d: %s)." % [renamed, error_string(renamed)])
	if not store.mark_verified(version, _manifest_sha256):
		return _fail("The new version could not be marked verified; the selected version is unchanged.")
	DirAccess.remove_absolute(part)
	DirAccess.remove_absolute(part + ".next")
	DirAccess.remove_absolute(part + ".json")
	_say("Version %s is ready to install." % version)
	return {"ok": true, "error": "", "version": version}


## Switches to the staged version. The caller must have confirmed that no game or manager is running.
func activate() -> Dictionary:
	if manifest.is_empty():
		return _fail("There is no update to install.")
	var version: String = str(manifest["version"])
	if not store.activate(version, str(manifest["build_id"])):
		return _fail("The new version could not be selected; the current version is unchanged.")
	var state: Dictionary = store.read_state()
	var highest: Dictionary = _highest()
	highest[settings.channel()] = version
	state["highest"] = highest
	store.write_state(state)
	return {"ok": true, "error": "", "version": version}


func _download_with_retries(url: String, part: String, size: int, sha256: String) -> Dictionary:
	var last: Dictionary = {}
	for attempt: int in retry_delays.size() + 1:
		if not settings.enabled():
			return _fail("Updates are off.")
		_say("Downloading...")
		last = await download.download_archive(url, part, size, sha256)
		if last["ok"]:
			return last
		if UpdateData.flag(last.get("refused")):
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
	var retry: String = str(UpdateData.dict(answer["headers"]).get("retry-after", ""))
	var wait: int = _bounded_header(retry, UpdateSettings.MAX_BACKOFF_SECONDS)
	var extra: String = " Try again in %d s." % wait if wait > 0 else ""
	return _fail("Could not reach the update server: %s.%s" % [answer["error"], extra])


func _record_backoff(answer: Dictionary, stamp: int) -> void:
	var status: int = UpdateData.integer(answer["status"])
	if status != 403 and status != 429:
		return
	var headers: Dictionary = UpdateData.dict(answer["headers"])
	var retry: String = str(headers.get("retry-after", ""))
	var reset: String = str(headers.get("x-ratelimit-reset", ""))
	var delay: int = _bounded_header(retry, UpdateSettings.MAX_BACKOFF_SECONDS)
	var reset_stamp: int = _bounded_header(reset, stamp + UpdateSettings.MAX_BACKOFF_SECONDS)
	if reset_stamp > stamp:
		delay = maxi(delay, reset_stamp - stamp)
	if delay == 0:
		delay = UpdateSettings.MAX_BACKOFF_SECONDS
	settings.defer_checks_until(stamp + delay, stamp)


## Validate all digits while saturating before conversion, including values beyond a signed integer.
static func _bounded_header(value: String, maximum: int) -> int:
	var digits: String = value.strip_edges().trim_prefix("+")
	var bounded: int = 0
	for index: int in digits.length():
		var digit: int = digits.unicode_at(index) - 48
		if digit < 0 or digit > 9:
			return 0
		bounded = mini(maximum, bounded * 10 + digit)
	return bounded


func _fail(message: String) -> Dictionary:
	_say(message)
	return {"ok": false, "error": message, "update": false}


func _say(text: String) -> void:
	if not _quiet_check:
		status_changed.emit(text)

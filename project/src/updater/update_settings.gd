class_name UpdateSettings
extends RefCounted
## The "updates" object of launcher-settings.json (shared with the other launcher settings, which it keeps).
## Checks default on; an explicit player opt-out is preserved. Off means no update network requests.
## With `kit` set (game#10141) the PER_KIT values live in that kit's state.json instead, so every kit on a PC follows
## its own channel and its own check results; the per-user values of those keys are ignored.

const SETTINGS_PATH: String = "user://launcher-settings.json"
const CHECK_INTERVAL_SECONDS: int = 43200
const MAX_BACKOFF_SECONDS: int = 3600
const PER_KIT: PackedStringArray = ["channel", "wanted_channel", "last_check", "available_version", "dismissed_version"]

## This install's own store (UpdateHome); null keeps everything per user (the Linux AppImage).
var kit: UpdateStore = null

var _path: String
var _release: String = ""


func _init(settings_path: String = SETTINGS_PATH) -> void:
	_path = settings_path


## The release this launcher runs. A start of the kit folder records it for the versions installed under it.
func note_release(release: String, from_kit_folder: bool) -> void:
	if kit == null or release == "0.0.0" or not UpdateVersion.is_valid(release):
		return
	_release = release
	if not from_kit_folder:
		return
	var state: Dictionary = kit.read_state()
	if str(state.get("kit_release", "")) != release:
		state["kit_release"] = release
		kit.write_state(state)


## The channel of a kit the player has not chosen one for: a pre-release kit follows Preview, any other Stable. Private
## is only ever a choice: a private test kit reports the plain game version.
func _default_channel() -> String:
	var release: String = str(kit.read_state().get("kit_release", _release))
	return "preview" if UpdateVersion.is_prerelease(release) else "stable"


func enabled() -> bool:
	return _updates().get("enabled", true) == true


func set_enabled(value: bool) -> bool:
	return _store("enabled", value)


## What the launcher shows and checks: a choice that is still only a wish (Stable on a preview, launcher#223; Preview
## on a private kit, launcher#226) counts here at once.
func channel() -> String:
	var wanted: Variant = _updates().get("wanted_channel")
	return str(wanted) if wanted == "stable" or wanted == "preview" else followed_channel()


## The saved channel, which the hand-over follows and launchers already published read: "stable", "preview", or
## "private" (only while a repository and a token are both saved). Without a choice: stable, or for a kit what its
## release says.
func followed_channel() -> String:
	var saved: Variant = _updates().get("channel")
	if saved == "private" and private_ready():
		return "private"
	if saved == "preview" or saved == "stable":
		return str(saved)
	return "stable" if kit == null else _default_channel()


## Refuses "private" (returns false, nothing stored) until a repository and a token are saved.
func set_channel(value: String) -> bool:
	if value == "private" and not private_ready():
		return false
	if not UpdateData.text(_updates().get("wanted_channel")).is_empty():
		_store("wanted_channel", "")
	return _store("channel", value if value == "private" or value == "preview" else "stable")


## Stable chosen on a preview: nothing has switched yet, so the saved channel stays. A download that fails or a No
## must leave the next start on the same preview.
func want_stable() -> bool:
	return set_channel("stable") if kit == null else _store("wanted_channel", "stable")


## Preview chosen on a private kit: the kit keeps its saved channel, also when the download fails or on a No.
func want_preview() -> bool:
	return _store("wanted_channel", "preview")


## A stable the updater installed has come up: the wish is now the saved channel.
func keep_wanted() -> void:
	if _updates().get("wanted_channel") == "stable":
		set_channel("stable")


## The private channel's repository ("owner/name") and access token. They live only in this file: the repository
## because the public source must not name it, the token because it is a secret. Nothing else ever stores or
## prints either one.
func private_repo() -> String:
	var value: String = UpdateData.text(_updates().get("private_repo"))
	return value if UpdateRules.is_repo_slug(value) else ""


func private_token() -> String:
	var value: String = UpdateData.text(_updates().get("private_token"))
	return value if UpdateRules.is_token(value) else ""


func private_ready() -> bool:
	return not private_repo().is_empty() and not private_token().is_empty()


## Saves both values (trimmed) or neither: false when either is malformed.
func set_private_access(repo: String, token: String) -> bool:
	var slug: String = repo.strip_edges()
	var secret: String = token.strip_edges()
	if not UpdateRules.is_repo_slug(slug) or not UpdateRules.is_token(secret):
		return false
	var document: Dictionary = _document()
	var updates: Dictionary = _updates_of(document)
	updates["private_repo"] = slug
	updates["private_token"] = secret
	document["updates"] = updates
	return _write(document)


## Forgets the repository and the token and leaves the private channel.
func clear_private_access() -> bool:
	var was_private: bool = _updates().get("channel") == "private"
	var document: Dictionary = _document()
	var updates: Dictionary = _updates_of(document)
	updates.erase("private_repo")
	updates.erase("private_token")
	document["updates"] = updates
	var written: bool = _write(document)
	return (not was_private or _store("channel", _channel_after_private())) and written


## Leaving Private switches nothing: with a preview selected in this folder the channel is Preview, else the folder's
## default. A saved "stable" would make the next start pass over that preview.
func _channel_after_private() -> String:
	if kit == null:
		return ""
	return "preview" if UpdateVersion.is_prerelease(str(kit.read_pointer("current.json").get("version", ""))) else ""


## Check once when the launcher starts (only while enabled). Default on.
func check_on_start() -> bool:
	return _updates().get("check_on_start") != false


func set_check_on_start(value: bool) -> bool:
	return _store("check_on_start", value)


## The version the player answered No to at the startup prompt ("" = none). Only a newer version asks again.
func dismissed_version() -> String:
	return UpdateData.text(_updates().get("dismissed_version"))


func set_dismissed_version(value: String) -> bool:
	return _store("dismissed_version", value)


## "host:port" or empty.
func proxy() -> String:
	var value: Variant = _updates().get("proxy")
	return value if value is String else ""


func set_proxy(value: String) -> bool:
	return _store("proxy", value.strip_edges())


func last_check() -> int:
	return UpdateData.integer(_updates().get("last_check", 0))


func etag() -> String:
	var value: Variant = _updates().get("etag")
	return value if value is String else ""


func record_check(now: int, etag_value: String) -> bool:
	return _store("last_check", now) and _store("etag", etag_value)


## The newest version a check found and has not been installed yet ("" = none). Lets a startup check skip the
## 12 hour spacing while a known update is pending.
func available_version() -> String:
	return UpdateData.text(_updates().get("available_version"))


func set_available_version(value: String) -> bool:
	if available_version() == value:
		return true
	return _store("available_version", value)


## True while a remembered update is newer than the installed version.
func update_pending(installed: String) -> bool:
	var version: String = available_version()
	return not version.is_empty() and UpdateVersion.is_valid(version) and UpdateVersion.compare(version, installed) > 0


func check_due(now: int) -> bool:
	return enabled() and now >= retry_until(now) and now - last_check() >= CHECK_INTERVAL_SECONDS


func retry_until(now: int = 0) -> int:
	var stamp: int = now if now > 0 else int(Time.get_unix_time_from_system())
	var saved: float = UpdateData.number(_updates().get("retry_until", 0))
	if not is_finite(saved) or saved <= float(stamp):
		return 0
	var bounded: int = int(minf(saved, float(stamp + MAX_BACKOFF_SECONDS)))
	if saved > float(bounded):
		# Repair older excessive deadlines once, so the cap does not slide on each restart.
		_store("retry_until", bounded)
	return bounded


func defer_checks_until(stamp: int, now: int = 0) -> bool:
	var clock_stamp: int = now if now > 0 else int(Time.get_unix_time_from_system())
	return _store("retry_until", mini(stamp, clock_stamp + MAX_BACKOFF_SECONDS) if stamp > clock_stamp else 0)


## Mark only when the enabled panel displays the note; it remains visible for that session.
func take_startup_notice() -> bool:
	if not enabled() or _updates().get("startup_notice_seen") == true:
		return false
	return _store("startup_notice_seen", true)


func _store(key: String, value: Variant) -> bool:
	if kit != null and PER_KIT.has(key):
		var state: Dictionary = kit.read_state()
		state[key] = value
		return kit.write_state(state)
	var document: Dictionary = _document()
	var updates: Dictionary = _updates_of(document)
	updates[key] = value
	document["updates"] = updates
	return _write(document)


## The player went back from a preview (launcher#223). A launcher from before game#10141 reads these per user. A kit's
## own values are not touched: its Stable choice is what led here, and the shared store must hold none.
func follow_stable() -> void:
	var document: Dictionary = _document()
	var updates: Dictionary = _updates_of(document)
	updates["channel"] = "stable"
	updates.erase("available_version")
	updates.erase("dismissed_version")
	updates.erase("last_check")
	document["updates"] = updates
	_write(document)


## GitHub asked for a pause (403 or 429): the headers say how long.
func record_backoff(answer: Dictionary, stamp: int) -> void:
	var status: int = UpdateData.integer(answer["status"])
	if status != 403 and status != 429:
		return
	var headers: Dictionary = UpdateData.dict(answer["headers"])
	var retry: String = str(headers.get("retry-after", ""))
	var reset: String = str(headers.get("x-ratelimit-reset", ""))
	var delay: int = UpdateData.bounded_header(retry, MAX_BACKOFF_SECONDS)
	var reset_stamp: int = UpdateData.bounded_header(reset, stamp + MAX_BACKOFF_SECONDS)
	if reset_stamp > stamp:
		delay = maxi(delay, reset_stamp - stamp)
	if delay == 0:
		delay = MAX_BACKOFF_SECONDS
	defer_checks_until(stamp + delay, stamp)


## What the readers see: the user's file, with the kit's own values in place of the per-kit keys.
func _updates() -> Dictionary:
	var updates: Dictionary = _updates_of(_document())
	if kit == null:
		return updates
	var state: Dictionary = kit.read_state()
	for key: String in PER_KIT:
		updates.erase(key)
		if state.has(key):
			updates[key] = state[key]
	return updates


static func _updates_of(document: Dictionary) -> Dictionary:
	var value: Variant = document.get("updates")
	return value if value is Dictionary else {}


func _document() -> Dictionary:
	return UpdateJsonFile.read(_path)


func _write(document: Dictionary) -> bool:
	document["format"] = "eawr-launcher-settings"
	document["version"] = 1
	return UpdateJsonFile.write(_path, document)

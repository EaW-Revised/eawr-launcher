class_name UpdateSettings
extends RefCounted
## The "updates" object of launcher-settings.json (shared with the other launcher settings, which it keeps).
## Checks default on; an explicit player opt-out is preserved. Off means no update network requests.

const SETTINGS_PATH: String = "user://launcher-settings.json"
const CHECK_INTERVAL_SECONDS: int = 43200

var _path: String


func _init(settings_path: String = SETTINGS_PATH) -> void:
	_path = settings_path


func enabled() -> bool:
	return _updates().get("enabled", true) == true


func set_enabled(value: bool) -> bool:
	return _store("enabled", value)


## "stable" (default) or "preview".
func channel() -> String:
	return "preview" if _updates().get("channel") == "preview" else "stable"


func set_channel(value: String) -> bool:
	return _store("channel", "preview" if value == "preview" else "stable")


## Check once when the launcher starts (only while enabled). Default on.
func check_on_start() -> bool:
	return _updates().get("check_on_start") != false


func set_check_on_start(value: bool) -> bool:
	return _store("check_on_start", value)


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
	var document: Dictionary = _document()
	var updates: Dictionary = _updates_of(document)
	updates["last_check"] = now
	updates["etag"] = etag_value
	document["updates"] = updates
	return _write(document)


func check_due(now: int) -> bool:
	return enabled() and now >= retry_until() and now - last_check() >= CHECK_INTERVAL_SECONDS


func retry_until() -> int:
	return UpdateData.integer(_updates().get("retry_until", 0))


func defer_checks_until(stamp: int) -> bool:
	return _store("retry_until", stamp)


## Mark only when the enabled panel displays the note; it remains visible for that session.
func take_startup_notice() -> bool:
	if not enabled() or _updates().get("startup_notice_seen") == true:
		return false
	return _store("startup_notice_seen", true)


func _store(key: String, value: Variant) -> bool:
	var document: Dictionary = _document()
	var updates: Dictionary = _updates_of(document)
	updates[key] = value
	document["updates"] = updates
	return _write(document)


func _updates() -> Dictionary:
	return _updates_of(_document())


static func _updates_of(document: Dictionary) -> Dictionary:
	var value: Variant = document.get("updates")
	return value if value is Dictionary else {}


func _document() -> Dictionary:
	return UpdateJsonFile.read(_path)


func _write(document: Dictionary) -> bool:
	document["format"] = "eawr-launcher-settings"
	document["version"] = 1
	return UpdateJsonFile.write(_path, document)

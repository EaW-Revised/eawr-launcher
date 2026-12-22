class_name UpdateStripModel
extends RefCounted
## What the always-visible update strip says and which buttons it offers, as plain data (no nodes).
## The strip never goes away by itself: it stays while an update is known, while one is being fetched, after a
## failure, and with automatic checks off. Only "checks on and nothing to report" shows nothing.

const MONTHS: PackedStringArray = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

const KIND_NONE: String = "none"
const KIND_AVAILABLE: String = "available"
const KIND_DOWNLOADING: String = "downloading"
const KIND_FAILED: String = "failed"
const KIND_OFF: String = "off"

const ACTION_UPDATE: String = "update"
const ACTION_NOTES: String = "notes"
const ACTION_CHECK: String = "check"
const ACTION_RETRY: String = "retry"
const ACTION_CANCEL: String = "cancel"
const ACTION_BACK: String = "back"

## Appended to the strip text while automatic checks are off (v7 frame `off`).
const OFF_NOTE: String = " (automatic checks are off)"

const LABELS: Dictionary = {
	"update": "Update now", "notes": "What is new", "check": "Check now", "retry": "Retry", "cancel": "Cancel",
	"back": "Go back to stable",
}


## `snapshot`: enabled (bool), phase ("idle" | "checking" | "downloading" | "installing"), failure (String),
## progress (0..1, or -1 when unknown), version (the update known now, "" = none), channel, last_check (unix, 0 = never),
## offset_minutes (local time zone), can_install (the update is loaded, so Update now can start), blocker (why this
## folder cannot update, "" = it can), older (the known version is the stable behind the installed preview),
## note (what the player has to do for the update, "" = nothing).
## Returns {"kind", "text", "actions": Array[String], "progress": float, "visible": bool}.
static func describe(snapshot: Dictionary) -> Dictionary:
	var blocker: String = str(snapshot.get("blocker", ""))
	if not blocker.is_empty():
		return _make(KIND_OFF, blocker, [], -1.0)
	var enabled: bool = snapshot.get("enabled", true) == true
	var phase: String = str(snapshot.get("phase", "idle"))
	var failure: String = str(snapshot.get("failure", ""))
	var version: String = str(snapshot.get("version", ""))
	var progress: float = UpdateData.number(snapshot.get("progress", -1.0))
	var checked: String = last_checked_text(UpdateData.integer(snapshot.get("last_check", 0)), UpdateData.integer(snapshot.get("offset_minutes", 0)))
	var channel_note: String = " (%s channel)" % str(snapshot.get("channel", "stable")).capitalize() \
		if str(snapshot.get("channel", "stable")) != "stable" else ""
	if phase == "downloading":
		var percent: String = " %d%%" % int(progress * 100.0) if progress >= 0.0 else ""
		return _make(KIND_DOWNLOADING, "Downloading %s%s%s" % [version, channel_note, percent], [ACTION_CANCEL], progress)
	if phase == "verifying":
		return _make(KIND_DOWNLOADING, "Verifying files for %s ..." % version, [ACTION_CANCEL], -1.0)
	if phase == "installing":
		return _make(KIND_DOWNLOADING, "Installing %s ..." % version, [], -1.0)
	if not failure.is_empty():
		return _make(KIND_FAILED, failure, [ACTION_RETRY], -1.0)
	if phase == "checking" and not enabled:
		return _make(KIND_OFF, "Checking for updates ...", [], -1.0)
	if not version.is_empty() and snapshot.get("older", false) == true:
		var text: String = "Stable %s is older than your preview" % version
		return _make(KIND_AVAILABLE if enabled else KIND_OFF, text if enabled else text + OFF_NOTE,
			[ACTION_BACK, ACTION_NOTES], -1.0)
	if not version.is_empty():
		channel_note += str(snapshot.get("note", ""))
		if not enabled:
			# As v7: the grey strip keeps Update now and What is new next to Check now. Without a loaded update they
			# run one manual check first (UpdatesPanel.update_now, UpdateStrip._on_notes); nothing runs by itself.
			return _make(KIND_OFF, "Update available: %s%s - %s%s" % [version, channel_note, checked, OFF_NOTE],
				[ACTION_CHECK, ACTION_UPDATE, ACTION_NOTES], -1.0)
		return _make(KIND_AVAILABLE, "Update available: %s%s" % [version, channel_note], [ACTION_UPDATE, ACTION_NOTES], -1.0)
	if not enabled:
		return _make(KIND_OFF, "No update known - %s%s" % [checked, OFF_NOTE], [ACTION_CHECK], -1.0)
	return _make(KIND_NONE, "", [], -1.0)


static func _make(kind: String, text: String, actions: Array[String], progress: float) -> Dictionary:
	return {"kind": kind, "text": text, "actions": actions, "progress": progress, "visible": kind != KIND_NONE}


static func last_checked_text(stamp: int, offset_minutes: int) -> String:
	return "last checked %s" % date_text(stamp, offset_minutes, true) if stamp > 0 else "never checked"


## "28 Nov 2026" or, with time, "28 Nov 2026 15:30". `stamp` is Unix seconds; `offset_minutes` is the local time zone.
static func date_text(stamp: int, offset_minutes: int, with_time: bool = false) -> String:
	var parts: Dictionary = Time.get_datetime_dict_from_unix_time(stamp + offset_minutes * 60)
	var text: String = "%d %s %d" % [UpdateData.integer(parts["day"]), MONTHS[UpdateData.integer(parts["month"]) - 1], UpdateData.integer(parts["year"])]
	if with_time:
		text += " %02d:%02d" % [UpdateData.integer(parts["hour"]), UpdateData.integer(parts["minute"])]
	return text


## The ISO time of the release GitHub lists for `version` ("2026-11-27T10:00:00Z"), as Unix seconds; 0 when the
## cached listing does not contain it.
static func release_stamp(listing_text: String, version: String) -> int:
	var json: JSON = JSON.new()
	if listing_text.is_empty() or json.parse(listing_text) != OK or not json.data is Array:
		return 0
	for entry: Variant in json.data:
		if not entry is Dictionary:
			continue
		var release: Dictionary = entry
		var tag: String = str(release.get("tag_name", "")).trim_prefix("v")
		if tag == version.trim_prefix("v") and release.get("draft") != true:
			var published: String = str(release.get("published_at", ""))
			if published.length() >= 10:
				return int(Time.get_unix_time_from_datetime_string(published.left(19)))
	return 0

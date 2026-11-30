class_name UpdateStripSnapshot
extends RefCounted
## Reads the updates panel into what the strip and the About panel show.


static func offset_minutes() -> int:
	return UpdateData.integer(Time.get_time_zone_from_system().get("bias", 0))


## What the strip shows: see UpdateStripModel.describe.
static func strip(panel: UpdatesPanel) -> Dictionary:
	var client: UpdateClient = panel.client
	var version: String = UpdateData.text(client.manifest.get("version", ""))
	if version.is_empty() and client.settings.update_pending(client.installed_version):
		version = client.settings.available_version()
	var state: Dictionary = UpdateStripModel.describe({
		"enabled": client.settings.enabled(), "phase": panel.phase, "failure": panel.failure, "progress": panel.progress,
		"version": version, "channel": client.settings.channel(), "last_check": client.settings.last_check(),
		"offset_minutes": offset_minutes(), "can_install": not client.manifest.is_empty(),
	})
	state["version"] = version
	return state


## True while an update is known or on its way (the badge on About).
static func update_known(panel: UpdatesPanel) -> bool:
	return strip(panel).get("kind") == UpdateStripModel.KIND_AVAILABLE or panel.phase == "downloading"


static func last_checked_line(panel: UpdatesPanel) -> String:
	var stamp: int = panel.client.settings.last_check()
	if stamp <= 0:
		return "Not checked yet."
	return "Last checked %s." % UpdateStripModel.date_text(stamp, offset_minutes(), true)


## The game release date the cached release listing gives for the installed version, "" when it is not known.
static func release_date(panel: UpdatesPanel) -> String:
	var path: String = panel.client.store.root.path_join("listing.json")
	if not FileAccess.file_exists(path):
		return ""
	var stamp: int = UpdateStripModel.release_stamp(FileAccess.get_file_as_string(path), panel.client.installed_version)
	return UpdateStripModel.date_text(stamp, offset_minutes()) if stamp > 0 else ""

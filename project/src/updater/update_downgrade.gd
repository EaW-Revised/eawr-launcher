class_name UpdateDowngrade
extends RefCounted
## Going back from a preview to the older stable release (launcher#223). Only ever offered, never automatic, and
## installed only after a yes (UpdateGuard).
##
## A Linux AppImage is replaced like for any update. A Windows folder install cannot take an older release into its own
## updates/ folder: a stable launcher from before game#10141 does not know that folder, so it would never confirm its
## start there (the hand-over then gives up on it) and would follow the old shared store instead. So the older release
## goes into that shared store, which every launcher knows (one under its versions/ keeps using it), and the folder
## the player unzipped gets the issue #96 hand-over start scene, which follows that store. Switching back to Preview
## installs into the same store. Nothing of the player's is moved or deleted.

## The key of the shared store's state.json that says the player went back: UpdateLegacy then keeps the store.
const MARKER: String = "chosen_stable"
const OPTED_OUT: String = "This folder holds launcher/handover.off, so it cannot be pointed at the stable version. " \
	+ "Remove that file and try again."
const NOT_A_GAME_FOLDER: String = "This folder cannot be pointed at the stable version. Download the stable release " \
	+ "into a new folder instead."
const NOT_SELECTED: String = "The stable version could not be selected; the current version is unchanged."


static func is_downgrade(candidate: Dictionary) -> bool:
	return UpdateData.flag(candidate.get("downgrade"))


## The player's pick in the channel list. On a preview, Stable stays a wish until a stable has really started: saved
## as the channel, it would make the next start from an already published folder launcher pass over this preview for
## an older one.
static func choose_channel(client: UpdateClient, target: String) -> void:
	var release: String = client.installed_version
	if release == "0.0.0":  # the service has not answered: what this store has selected tells
		release = str(client.store.read_pointer("current.json").get("version", ""))
	if target == "stable" and UpdateVersion.is_prerelease(release):
		client.settings.want_stable()
	else:
		client.settings.set_channel(target)


## Going back on Linux: the preview left behind no longer counts as accepted, so Preview offers it again. The older
## launcher reads this, so it is written before the image is swapped.
static func forget_preview(store: UpdateStore) -> void:
	var state: Dictionary = store.read_state()
	var highest: Dictionary = UpdateData.dict(state.get("highest"))
	if highest.erase("preview"):
		state["highest"] = highest
		store.write_state(state)


## The status line for a found release.
static func found_text(candidate: Dictionary, installed: String) -> String:
	if is_downgrade(candidate):
		return "Stable %s is available. It is older than your preview %s." % [candidate["version"], installed]
	var kind: String = "Private test kit" if UpdateData.flag(candidate.get("private")) else "Version"
	return "%s %s is available." % [kind, candidate["version"]]


## `chosen` (UpdateFeed.choose) unless it offers nothing and the player, on the Stable channel, has a preview that is
## newer than every stable: then the newest stable.
static func offer(client: UpdateClient, listing: String, chosen: Dictionary) -> Dictionary:
	if UpdateData.flag(chosen.get("update")) or client.settings.channel() != "stable" or client.on_kit():
		return chosen
	if not UpdateImageFlow.active(client) and client.legacy_root.is_empty():
		return chosen
	var older: Dictionary = UpdateFeed.older_stable(listing, client.installed_version,
		str(client._highest().get("stable", "")), client.download.allow_loopback, UpdateImageFlow.os_name(client))
	return older if UpdateData.flag(older.get("update")) else chosen


## Where the candidate is staged, activated and started from: the shared store for an older release of a folder
## install, else this install's own.
static func store_for(client: UpdateClient) -> UpdateStore:
	if not is_downgrade(client.candidate) or UpdateImageFlow.active(client) or client.legacy_root.is_empty() \
			or UpdateHome.same_folder(client.store.root, client.legacy_root):
		return client.store
	return UpdateStore.new(client.legacy_root)


## The unzipped folder the player starts the launcher from: the running folder, or the one whose updates/ holds the
## running version. "" when a version of the shared store runs: an older launcher's heal already covers its folder,
## unless the store remembers which one it was.
static func start_folder(client: UpdateClient) -> String:
	var running: String = client.player_root.replace("\\", "/").trim_suffix("/")
	if client.store.running_version(running).is_empty():
		return running
	if not UpdateHome.same_folder(client.store.root, client.legacy_root):
		return client.store.root.get_base_dir()
	var remembered: String = client.store.original_folder()
	return remembered if UpdateOriginalHeal.is_player_folder(remembered) else ""


## Why this install cannot go back ("" = it can). Asked before anything is downloaded.
static func refusal(client: UpdateClient) -> String:
	if not is_downgrade(client.candidate) or UpdateImageFlow.active(client):
		return ""
	var folder: String = start_folder(client)
	if folder.is_empty():
		return ""
	if not UpdateOriginalHeal.is_player_folder(folder):
		return NOT_A_GAME_FOLDER
	if FileAccess.file_exists(folder.path_join("launcher").path_join(UpdateOriginalHeal.OPT_OUT)):
		return OPTED_OUT
	var project: String = FileAccess.get_file_as_string(folder.path_join("launcher/project.godot"))
	if not project.contains(UpdateOriginalHeal.MAIN_LINE) and not project.contains(UpdateOriginalHeal.STUB_LINE):
		return NOT_A_GAME_FOLDER
	return ""


## Selects the staged older release in the shared store and points the player's folder at that store. A failure
## leaves the selection as it was.
static func activate(client: UpdateClient, version: String) -> Dictionary:
	var blocked: String = refusal(client)
	if not blocked.is_empty():
		return client._fail(blocked)
	var into: UpdateStore = store_for(client)
	var before: Dictionary = into.read_pointer("current.json")
	if not into.activate(version, str(client.manifest["build_id"])):
		return client._fail(NOT_SELECTED)
	var folder: String = start_folder(client)
	if not folder.is_empty() and UpdateOriginalHeal.heal_folder(folder) != UpdateOriginalHeal.Result.HEALED:
		_select_again(into, before)
		return client._fail(NOT_SELECTED)
	_record(client, into, version)
	return {"ok": true, "error": "", "version": version}


static func _select_again(into: UpdateStore, before: Dictionary) -> void:
	var path: String = into.root.path_join("current.json")
	if before.is_empty():
		DirAccess.remove_absolute(path)
	else:
		UpdateJsonFile.write(path, before)
	var state: Dictionary = into.read_state()
	state["pending_confirm"] = ""
	into.write_state(state)


## What the older release reads: the channel per user (launchers before 0.2.7), and none of the preview's per-kit
## values in the shared store, so a newer launcher there follows its own release.
static func _record(client: UpdateClient, into: UpdateStore, version: String) -> void:
	var state: Dictionary = into.read_state()
	for key: String in UpdateSettings.PER_KIT:
		state.erase(key)
	state.erase("kit_release")
	var highest: Dictionary = UpdateData.dict(state.get("highest"))
	highest["stable"] = version
	if not into.is_verified(str(highest.get("preview", ""))):
		highest.erase("preview")
	state["highest"] = highest
	state[MARKER] = version
	into.write_state(state)
	client.settings.follow_stable()
	# If stable never comes up, the folder's own launcher must still hand over to this preview.
	if into != client.store:
		client.settings.set_channel("preview")

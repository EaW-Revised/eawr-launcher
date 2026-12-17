class_name UpdateHandover
extends RefCounted
## Every start path ends in the installed version the updater selected (issue #96). A start from a PORTABLE folder
## (the folder the player unzipped, not under versions/) runs this check: when the version selected in that folder's
## own updates/ is newer than the folder's release, the launcher restarts into it. On the Stable channel a preview is
## never started (game#10141).
## No loop: a hand-over target lives under versions/, and a managed folder never asks (UpdateStore.running_version).
## A version that has never confirmed a start is tried at most twice, however it was chosen, so a broken version
## cannot trap the player; the folder's own launcher keeps working then.

## How many times an unconfirmed version may be handed over to.
const MAX_UNCONFIRMED_TRIES: int = 2


## {"version", "build_id", "note"} to run instead of this portable folder, or {} to stay. `installed` is the game
## release of the running folder. The pointer is resolved current, else previous, else the newest folder that has come
## up before. With the Stable channel a selected preview is passed over for the newest stable that has come up before;
## the pointer stays, so the Preview channel returns to it. Private kit names are not versions and are never passed over.
static func target(store: UpdateStore, installed: String, channel: String = "stable") -> Dictionary:
	var selected: Dictionary = store.resolve()
	if selected.is_empty():
		return {}
	var version: String = str(selected["version"])
	if channel == "stable" and UpdateVersion.is_prerelease(version):
		selected = store.installed_stable(version)
		if selected.is_empty():
			return {}
		version = str(selected["version"])
	# A folder that is as new or newer stays. Names that are not versions (a private kit's tag) cannot be compared:
	# the selection stands.
	if UpdateVersion.is_valid(version) and UpdateVersion.is_valid(installed) and UpdateVersion.compare(version, installed) <= 0:
		return {}
	if not store.is_confirmed(version) and store.note_handoff(version) > MAX_UNCONFIRMED_TRIES:
		return {}
	return selected


## The native launcher's log of this session: it sits in the folder that holds next-action.json (a managed session
## is started through EAWR.exe with the same --user-data folder, so the log also holds the replaced session's lines).
static func native_log(options: Dictionary) -> String:
	var action: String = str(options.get("--eawr-launch-loop", ""))
	if not action.is_empty():
		return action.get_base_dir().path_join("launcher.log")
	var user_data: String = str(options.get("--user-data", ""))
	return "" if user_data.is_empty() else user_data.path_join("launcher/launcher.log")


## What a start does about versions. A managed folder that got this far is confirmed; everything except it, the
## selected version and N-1 is pruned; the original folder an older launcher left behind is healed. A portable
## folder prunes what older updates left and returns the version to run instead ({} to stay).
static func on_start(client: UpdateClient, player_root: String, log_path: String = "") -> Dictionary:
	var store: UpdateStore = client.store
	var running: String = store.running_version(player_root)
	client.running_folder = running
	client.player_root = player_root
	client.settings.note_release(client.installed_version, running.is_empty() and client.blocker.is_empty())
	# A folder that cannot be written runs itself, and the old shared store stays: it may hold the player's only update.
	if not client.blocker.is_empty():
		return {}
	UpdateLegacy.migrate(client, player_root, log_path)
	if running.is_empty():
		store.cleanup()
		return target(store, client.installed_version, client.settings.followed_channel())
	var fresh: bool = store.pending_confirm() == running
	store.confirm(running)
	if not UpdateVersion.is_prerelease(client.installed_version):
		client.settings.keep_wanted()
	store.cleanup(PackedStringArray([running]))
	# Only a version still living in the old shared store has folders to heal (their stub reads that store).
	if UpdateHome.same_folder(store.root, client.legacy_root):
		UpdateOriginalHeal.run(store, player_root, log_path, fresh)
	return {}

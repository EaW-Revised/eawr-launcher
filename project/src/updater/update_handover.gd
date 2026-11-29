class_name UpdateHandover
extends RefCounted
## Every start path ends in the installed version the updater selected (issue #96). A start from a PORTABLE folder
## (the folder the player unzipped, not under versions/) runs this check: when the selected version is newer than
## the folder's own, the launcher restarts into it.
## No loop: a hand-over target lives under versions/, and a managed folder never asks (UpdateStore.running_version).
## A new version that never confirmed its first start is tried at most twice, so a broken version cannot trap the
## player; the folder's own launcher keeps working then.

## How many times an unconfirmed version may be handed over to.
const MAX_UNCONFIRMED_TRIES: int = 2


## {"version", "build_id", "note"} to run instead of this portable folder, or {} to stay. `installed` is the game
## release of the running folder. The pointer is resolved current, else previous, else the newest verified folder.
static func target(store: UpdateStore, installed: String) -> Dictionary:
	var selected: Dictionary = store.resolve()
	if selected.is_empty():
		return {}
	var version: String = str(selected["version"])
	# A folder that is as new or newer stays. Names that are not versions (a private kit's tag) cannot be compared:
	# the selection stands.
	if UpdateVersion.is_valid(version) and UpdateVersion.is_valid(installed) and UpdateVersion.compare(version, installed) <= 0:
		return {}
	if store.pending_confirm() == version and store.note_handoff() > MAX_UNCONFIRMED_TRIES:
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
	if running.is_empty():
		store.cleanup()
		return target(store, client.installed_version)
	var fresh: bool = store.pending_confirm() == running
	store.confirm(running)
	store.cleanup(PackedStringArray([running]))
	UpdateOriginalHeal.run(store, player_root, log_path, fresh)
	return {}

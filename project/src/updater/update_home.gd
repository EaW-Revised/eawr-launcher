class_name UpdateHome
extends RefCounted
## Where an install keeps its updates (game#10141): in updates/ inside the player's own folder, so two kits on one PC
## never see each other. A version installed there (updates/versions/<v>) uses that same store. The Linux AppImage
## replaces its own file and keeps its state in the user data folder. So does the Mac app: its own folder is inside the
## app, which the player replaces and macOS may run from a read-only place.

const FOLDER: String = "updates"
const BLOCKED_NOTE: String = "Updates need a folder you can write to; move the game folder, for example to Documents, to get updates."


## The store every launcher up to 0.2.6 shared (UpdateLegacy removes it).
static func shared_root() -> String:
	return ProjectSettings.globalize_path("user://updates").replace("\\", "/")


## The updater of this install. `image` is the running AppImage ("" = none).
static func client(player_root: String, os_name: String = OS.get_name(), image: String = UpdateAppImage.running_image()) -> UpdateClient:
	var in_user_data: bool = not image.is_empty() or os_name == HostPlatform.MACOS
	var root: String = shared_root() if in_user_data else store_root(player_root)
	var made: UpdateClient = UpdateClient.new(UpdateSettings.new(), UpdateStore.new(root), UpdateDownload.new())
	if image.is_empty():
		made.settings.kit = made.store
	made.opens_page = os_name == HostPlatform.MACOS
	if os_name == "Windows":
		made.legacy_root = shared_root()
		if not writable(root):
			made.blocker = BLOCKED_NOTE
	return made


static func store_root(player_root: String) -> String:
	var folder: String = player_root.replace("\\", "/").trim_suffix("/")
	var versions: String = folder.get_base_dir()
	var store: String = versions.get_base_dir()
	if versions.get_file() == "versions" and store.get_file() == FOLDER \
			and FileAccess.file_exists(folder.path_join(UpdateStore.VERIFIED)):
		return store
	return folder.path_join(FOLDER)


## Whether the store can be written, tried with a real file; a store that does not exist yet is made in its parent.
static func writable(root: String) -> bool:
	if FileAccess.file_exists(root):
		return false
	var folder: String = root if DirAccess.dir_exists_absolute(root) else root.get_base_dir()
	var probe: String = folder.path_join(".eawr-write-check-%d" % OS.get_process_id())
	var file: FileAccess = FileAccess.open(probe, FileAccess.WRITE)
	if file == null:
		return false
	file.close()
	DirAccess.remove_absolute(probe)
	return true


## `path` is `folder` or lies inside it. Windows paths compare without case.
static func within(path: String, folder: String) -> bool:
	if folder.is_empty():
		return false
	var inner: String = path.replace("\\", "/").simplify_path().trim_suffix("/") + "/"
	var outer: String = folder.replace("\\", "/").simplify_path().trim_suffix("/") + "/"
	return inner.to_lower().begins_with(outer.to_lower())


static func same_folder(first: String, second: String) -> bool:
	return within(first, second) and within(second, first)

class_name ManagerState
extends RefCounted
## Shared typed presentation state; ManagerModel owns request sequencing.

signal changed()
signal clear_stale_requested()
signal play_requested(profile: Dictionary, game_root: String)
signal unchecked_play_requested(profile: Dictionary)

var profile_lists: ManagerProfileLists = ManagerProfileLists.new()
var load_check: LoadCheckModel
var workshop_watch: WorkshopWatchModel
var file_conflicts: FileConflictsModel
var file_contributions: FileConflictsModel
## The file index behind the load order colours and the Conflicts tab (service 1.18).
var conflicts: ServiceConflictSource
var client: ModsServiceClient
var names: LayerNames
var game: Dictionary = {}
var records: Array[Dictionary] = []
var discovery_warnings: Array[Dictionary] = []
## Every profile in the picker. The built-in Unmodded FoC entry is always first, saved or not.
var profiles: Array[Dictionary] = []
var selected: Dictionary = {}
var selected_status: String = "unknown"
var selected_launchable: bool = false
var layer_rows: Array[Dictionary] = []
var banner: String = ""
## The banner text shown as a red problem bar, and what its Copy button copies (see show_problem).
var problem: String = ""
var problem_copy: String = ""
## The service failure the bar stands for ("" while none), what its Copy takes and the log it points to.
var service_code: String = ""
var service_copy: String = ""
var service_log: String = ""
var game_profile: String = ""
var can_clear_game_state: bool = false
var state_warning: String = ""
var instances: InstanceState = null
var linux_supervisor: bool = false
## Flow bookkeeping of the model (kept here so the model file stays under the line cap).
var _creation_queue: Array[Dictionary] = []
var _play_after_save: bool = false
var _preferred_id: String = ""
var _skipped: bool = false
var _batch_saved: int = 0
var guide_step: int = 0 # 0 = inactive, 1 = create, 2 = add, 3 = play
var guide_profile_id: String = ""
var _guide_creating: bool = false
var _pending_error: String = ""
var _validation_profile: Dictionary = {}
var _save_after_resolve: bool = false
signal locks_requested()
signal locks_updated()

## Running game instances per profile id, from the service's `profile.locks` (protocol 1.12): id -> Array of instance numbers.
var service_locks: Dictionary = {}
## Instances whose state file the service could not read; it then refuses every save and delete.
var unreadable_instances: Array[int] = []

const BUILTIN_ID: String = "builtin-unmodded-foc"
const BUILTIN_NAME: String = "Unmodded FoC"
const BUILTIN_FIXED: String = "Unmodded FoC is built in. It cannot be renamed or deleted."

## The profiles the player made (the built-in one does not count).
func user_profiles() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for profile: Dictionary in profiles:
		if str(profile.get("id", "")) != BUILTIN_ID:
			found.append(profile)
	return found

## Unmodded FoC leads the list. The service has it once it was used; until then it is an entry made here.
func put_builtin_first() -> void:
	var entry: Dictionary = {"id": BUILTIN_ID, "name": BUILTIN_NAME, "status": "ok", "builtin": true}
	for index: int in profiles.size():
		if str(profiles[index].get("id", "")) == BUILTIN_ID:
			entry = profiles[index]
			profiles.remove_at(index)
			break
	profiles.push_front(entry)

func builtin_unsaved() -> bool:
	for profile: Dictionary in profiles:
		if str(profile.get("id", "")) == BUILTIN_ID and profile.get("builtin") == true:
			return true
	return false

## What to select after the list loaded: the preferred profile, else the player's first; nothing while the card shows.
func profile_to_select(preferred: String, skipped: bool) -> String:
	var mine: Array[Dictionary] = user_profiles()
	var pick: String = "" if mine.is_empty() else str(mine[0].get("id", ""))
	for profile: Dictionary in profiles:
		if str(profile.get("id", "")) == preferred and (not mine.is_empty() or skipped):
			pick = preferred
	return pick

## The banner line for a failed request: what failed in plain words and the service message once, then each
## diagnostic that adds something, named by mod. No method, code, id or key (#98): failure_copy keeps those.
func failure_text(method: String, code: String, message: String, data: Dictionary) -> String:
	var said: String = PlayerWords.scrub(message, self)
	var error: String = "%s: %s" % [PlayerWords.action(method), said]
	if code == ServiceProtocol.SVC_PROFILE_LOCKED:
		error = "%s: %s" % [PlayerWords.action(method), locked_error(said, data)]
	for diagnostic: Dictionary in rows(data.get("diagnostics")):
		if str(diagnostic.get("message", "")) != message:
			var key: String = str(diagnostic.get("key", ""))
			error += "\n" + ("" if key.is_empty() else label_for_key(key) + ": ") + PlayerWords.scrub(str(diagnostic.get("message", "")), self)
	return error

## What Copy takes for a failed request: the banner text, then the method, code, raw message and every diagnostic
## with its code and key (the diagnostics export; raw ids are allowed here).
func failure_copy(method: String, code: String, message: String, data: Dictionary) -> String:
	var raw: String = "%s - %s: %s" % [method, code, message] if not code.is_empty() else "%s: %s" % [method, message]
	if code == ServiceProtocol.SVC_PROFILE_LOCKED:
		raw = "%s - %s: %s" % [method, code, locked_error(message, data, true)]
	for diagnostic: Dictionary in rows(data.get("diagnostics")):
		raw += "\n%s %s: %s" % [diagnostic.get("code", ""), diagnostic.get("key", ""), diagnostic.get("message", "")]
	return failure_text(method, code, message, data) + "\n\n" + raw

func selected_is_builtin() -> bool:
	return str(selected.get("id", "")) == BUILTIN_ID

## Rename and Delete never reach the service for the built-in profile: the message line says why, once.
func refuse_builtin() -> bool:
	if busy or not selected_is_builtin():
		return false
	show_error(BUILTIN_FIXED)
	return true

## This window's game state (issue 20): the starting or running profile, whether this manager may clear a stale
## state, and the stale-state warning. True when anything changed.
func set_game_state(profile: String, can_clear: bool, warning: String) -> bool:
	if game_profile == profile and can_clear_game_state == can_clear and state_warning == warning:
		return false
	game_profile = profile
	can_clear_game_state = can_clear
	state_warning = warning
	return true

func selected_locked() -> bool:
	var id: String = str(selected.get("id", ""))
	var running: Array = service_locks.get(id, []) if service_locks.get(id) is Array else []
	return not unreadable_instances.is_empty() or (instances != null and instances.profile_pending(id)) or (not game_profile.is_empty() and id == game_profile) or not running.is_empty()

## "in use by instance 1" / "in use by instances 1, 3"; empty when the service reports no lock for the profile.
func lock_note(id: String) -> String:
	var instances: Array = service_locks.get(id, []) if service_locks.get(id) is Array else []
	if instances.is_empty():
		return ""
	var numbers: PackedStringArray = PackedStringArray(instances.map(func(n: Variant) -> String: return str(int(str(n)))))
	return "in use by instance%s %s" % ["" if numbers.size() == 1 else "s", ", ".join(numbers)]

## The service's SVC-0016 message plus the unreadable instances from `error.data`. Only the copy names the state file.
static func locked_error(message: String, data: Dictionary, for_copy: bool = false) -> String:
	var text: String = message
	var unreadable: Array = data.get("unreadable", []) if data.get("unreadable") is Array else []
	if not unreadable.is_empty():
		var numbers: PackedStringArray = PackedStringArray(unreadable.map(func(n: Variant) -> String: return str(int(str(n)))))
		var which: String = "instance%s %s" % ["" if numbers.size() == 1 else "s", ", ".join(numbers)]
		text += ("\nThe game state of %s could not be read. Fix or remove its launcher/game-running.json, then try again." % which
			if for_copy else "\nThe launcher cannot tell whether %s %s still running. Close that game and try again; Copy has the details." % [which, "is" if numbers.size() == 1 else "are"])
	return text

var first_run: bool = false
var _busy: bool = false
var busy: bool:
	get:
		return _busy or (load_check != null and load_check.active)
	set(value):
		_busy = value
var loaded: bool = false
var game_checked: bool = false
var discovery_complete: bool = false
## Deterministic ids for transcript tests; production uses random ids independent of names.
var profile_id_factory: Callable = Callable()
var order_check: PlayerOrderCheck = PlayerOrderCheck.new()
var unchecked_profiles: Dictionary = {}
var workshop_updates: Dictionary = {}
var workshop_descriptions: Dictionary = {}


static func object(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func rows(value: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if value is Array:
		var array: Array = value
		for item: Variant in array:
			if item is Dictionary:
				result.append(item)
	return result


## The single display name for a layer key, from whichever service row knows it.
func layer_name(key: String) -> String:
	var service_name: String = ""
	for info: Dictionary in layer_rows + records:
		if str(info.get("key", "")) == key:
			service_name = str(info.get("name", ""))
			break
	return names.display(key, service_name)


## The mod's name as the player sees it (#98: never the raw key; a nameless local mod shows its folder name).
func label_for_key(key: String) -> String:
	var shown: String = layer_name(key)
	return PlayerWords.key_fallback(key) if shown == key else shown


func rename_layer(key: String, name: String) -> void:
	if not names.rename(key, name):
		banner = "The mod name could not be saved in the launcher settings."
	changed.emit()


func reset_layer_name(key: String) -> void:
	if not names.reset(key):
		banner = "The mod name could not be reset in the launcher settings."
	changed.emit()


func can_play() -> bool:
	return _play_available() and selected_launchable

func can_request_play() -> bool:
	return _play_available() and (selected_launchable or order_check.unchecked)

static func instance_limit(platform: String, configured: int, supervisor: bool = false) -> int:
	return 1 if HostPlatform.posix(platform) and not supervisor else configured

func _play_available() -> bool:
	return client.state == ModsServiceClient.State.READY and loaded and not busy \
		and ((instances == null and game_profile.is_empty()) or (instances != null and not instances.primary_uncertain() and instances.count() < instance_limit(OS.get_name(), names.max_instances(), linux_supervisor) and (not HostPlatform.posix() or linux_supervisor or game_profile.is_empty()))) \
		and not selected.is_empty() and not game_root().is_empty() \
		and selected_status == "ok" and download_note().is_empty() and not WorkshopCollectionProfile.incomplete(self)

func game_root() -> String:
	var root: Variant = game.get("root")
	return root if root is String else ""


## Forces of Corruption's Mods folder. The service names it, as the game's folder is not "corruption" in every edition.
func mods_dir() -> String:
	var folder: Variant = game.get("mods_folder")
	return ManualFolders.normalize(str(folder)) if folder is String else ZipModImport.mods_dir(game_root())


## The Play refusal for `profile` (the selected profile when null), or "" when it may play.
func download_note(profile: Variant = null) -> String:
	var checked: Dictionary = selected if profile == null else object(profile)
	for layer: Dictionary in rows(checked.get("layers")):
		if layer.get("enabled", true) != true or layer.get("unmanaged", false) == true:
			continue
		var key: String = str(layer.get("key", ""))
		for record: Dictionary in records + layer_rows:
			if str(record.get("key", "")) == key:
				if str(record.get("state", "")) == "downloading":
					return "Steam is downloading %s. Wait for Steam to finish before Play." % label_for_key(key)
				break
	return MissingMods.note(self, checked)


func refuse_download(profile: Variant = null) -> bool:
	var message: String = download_note(profile)
	if message.is_empty():
		return false
	banner = message
	changed.emit()
	return true

func apply_locks(result: Dictionary) -> void:
	locks_updated.emit()
	var locks: Dictionary = {}
	for entry: Dictionary in rows(result.get("locked")):
		locks[str(entry.get("profile", ""))] = entry.get("instances", [])
	var unreadable: Array[int] = []
	if result.get("unreadable") is Array:
		for number: Variant in result["unreadable"]:
			unreadable.append(int(str(number)))
	if locks != service_locks or unreadable != unreadable_instances:
		service_locks = locks
		unreadable_instances = unreadable
		changed.emit()

## Suggested profiles built from a playable mod. Unmodded FoC is not one of them: it is the built-in profile.
func suggestions() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for record: Dictionary in records:
		if str(record.get("role")) == "playable":
			var alias: String = str(record.get("alias", "")) if record.get("alias") is String else ""
			var key: String = str(record.get("key", ""))
			var service_name: String = alias if not alias.is_empty() else str(record.get("name", ""))
			items.append({"name": service_name, "label": names.display(key, service_name), "leaf": key})
	return items

## Names of tags the service sent as name and `how` only (`too_large`).
static func too_large_tags(detail: Dictionary) -> Array[String]:
	var names: Array[String] = []
	for tag: Dictionary in ManagerState.rows(detail.get("tags")):
		if tag.get("too_large") == true:
			names.append(str(tag.get("tag", "")))
	return names

func show_error(message: String) -> void:
	banner = message
	changed.emit()


## A problem: the banner draws as a red bar while it shows `message`; Copy takes `copy_text` (or the message).
func show_problem(message: String, copy_text: String = "") -> void:
	problem = message
	problem_copy = copy_text if not copy_text.is_empty() else message
	show_error(message)


## The service is gone: one red bar (v7 `prob`) with the cause and next step; Copy takes the code and log path.
func show_service_down(code: String, message: String, log_path: String) -> void:
	var log_file: String = log_path if not log_path.is_empty() else ProjectSettings.globalize_path("user://logs/godot.log")
	service_log = log_file
	if OS.get_name() == "Windows":
		log_file = log_file.replace("/", "\\")
	var text: String = ServiceProblem.bar_text(code)
	service_code = code
	service_copy = "%s\n%s: %s\nLog: %s" % [text, code, message, log_file]
	show_problem(text, service_copy)


## "Try again" on that bar: starts the service once more; a successful hello loads the lists again.
func retry_service() -> void:
	if client.state != ModsServiceClient.State.FAILED:
		return
	service_code = ""
	problem = ""
	problem_copy = ""
	banner = ""
	busy = false
	changed.emit()
	client.restart()

func on_state_changed(_state: ModsServiceClient.State) -> void:
	changed.emit()


## Whether the player switched the pre-Play load check on (the load check model asks, so it stays silent otherwise).
func check_enabled() -> bool:
	return names.check_mods_before_playing()

func _new_id() -> String:
	if profile_id_factory.is_valid():
		var id: String = profile_id_factory.call()
		return id
	return "profile-" + Crypto.new().generate_random_bytes(16).hex_encode()
func _new_profile(name: String) -> Dictionary:
	# Creation intent only. Format, version, launch defaults and acceptance are service-owned.
	return {"id": _new_id(), "name": name, "layers": []}


func guide_observe(profile: Dictionary) -> void:
	if guide_step != 2 or str(profile.get("id", "")) != guide_profile_id:
		return
	for layer: Dictionary in rows(profile.get("layers")):
		var key: String = str(layer.get("key", ""))
		if not key.is_empty() and not key.begins_with("base:") and not key.begins_with("builtin:"):
			guide_step = 3
			return


func guide_next() -> void:
	if guide_step == 2:
		guide_step = 3
	else:
		guide_step = 0
		guide_profile_id = ""
		first_run = false
	changed.emit()

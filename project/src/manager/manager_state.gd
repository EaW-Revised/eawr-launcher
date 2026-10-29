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
var client: ModsServiceClient
var names: LayerNames
var game: Dictionary = {}
var records: Array[Dictionary] = []
var discovery_warnings: Array[Dictionary] = []
var profiles: Array[Dictionary] = []
var selected: Dictionary = {}
var selected_status: String = "unknown"
var selected_launchable: bool = false
var layer_rows: Array[Dictionary] = []
var banner: String = ""
var game_profile: String = ""
var can_clear_game_state: bool = false

func selected_locked() -> bool:
	return not game_profile.is_empty() and str(selected.get("id", "")) == game_profile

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


func label_for_key(key: String) -> String:
	var shown: String = layer_name(key)
	return key if shown == key or key.is_empty() else "%s (%s)" % [shown, key]


func rename_layer(key: String, name: String) -> void:
	if not names.rename(key, name):
		banner = "The layer name could not be saved in the launcher settings."
	changed.emit()


func reset_layer_name(key: String) -> void:
	if not names.reset(key):
		banner = "The layer name could not be reset in the launcher settings."
	changed.emit()


func can_play() -> bool:
	return _play_available() and selected_launchable

func can_request_play() -> bool:
	return _play_available() and (selected_launchable or order_check.unchecked)

func _play_available() -> bool:
	return client.state == ModsServiceClient.State.READY and loaded and not busy and game_profile.is_empty() \
		and not selected.is_empty() and not game_root().is_empty() \
		and selected_status == "ok" and download_note().is_empty() and not WorkshopCollectionProfile.incomplete(self)

func game_root() -> String:
	var root: Variant = game.get("root")
	return root if root is String else ""


func download_note() -> String:
	for layer: Dictionary in rows(selected.get("layers")):
		if layer.get("enabled", true) != true or layer.get("unmanaged", false) == true:
			continue
		var key: String = str(layer.get("key", ""))
		for record: Dictionary in records + layer_rows:
			if str(record.get("key", "")) == key:
				if str(record.get("state", "")) == "downloading":
					return "Steam is downloading %s. Wait for Steam to finish before Play." % label_for_key(key)
				break
	return ""


func refuse_download() -> bool:
	var message: String = download_note()
	if message.is_empty():
		return false
	banner = message
	changed.emit()
	return true


func _new_id() -> String:
	if profile_id_factory.is_valid():
		var id: String = profile_id_factory.call()
		return id
	return "profile-" + Crypto.new().generate_random_bytes(16).hex_encode()

func _new_profile(name: String) -> Dictionary:
	# Creation intent only. Format, version, launch defaults and acceptance are service-owned.
	return {"id": _new_id(), "name": name, "layers": []}


func _load_check_changed() -> void:
	changed.emit()

func _load_check_finished(launch: bool) -> void:
	if launch and not selected.is_empty() and not refuse_download():
		play_requested.emit(selected, game_root())

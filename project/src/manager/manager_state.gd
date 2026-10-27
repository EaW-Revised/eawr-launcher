class_name ManagerState
extends RefCounted
## Shared typed presentation state; ManagerModel owns request sequencing.

signal changed()
signal play_requested(profile: Dictionary, game_root: String)
signal unchecked_play_requested(profile: Dictionary)

var load_check: LoadCheckModel
var file_conflicts: FileConflictsModel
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

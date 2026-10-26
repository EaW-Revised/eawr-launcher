class_name ManagerState
extends RefCounted
## Shared typed presentation state; ManagerModel owns request sequencing.

signal changed()
signal play_requested(profile: Dictionary, game_root: String)
signal unchecked_play_requested(profile: Dictionary)

var load_check: LoadCheckModel
var client: ModsServiceClient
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

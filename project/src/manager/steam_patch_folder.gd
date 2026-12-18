class_name SteamPatchFolder
extends RefCounted
## "Choose Steam folder...": the player names a copy of the Steam version whose patch a disc or GOG game may use. The
## folder goes into the native launcher's state file, which both the service and the next start read. The service then
## decides whether it fits; a folder that does not is forgotten again.

const KEY: String = "steam_patches"

signal accepted()

var _manager: ManagerModel
var _asked: bool = false
var _before: Variant = null


func _init(manager: ManagerModel) -> void:
	_manager = manager
	manager.changed.connect(_model_changed)


func available() -> bool:
	return not _manager.game_state_path.is_empty()


func choose(folder: String) -> void:
	if _manager.busy or folder.is_empty() or _manager.game_root().is_empty():
		return
	_before = UpdateJsonFile.read(_manager.game_state_path).get(KEY)
	if not save(_manager.game_state_path, KEY, folder):
		_manager.show_error("The Steam folder could not be saved.")
		return
	_asked = true
	_manager.find_game_again()


func _model_changed() -> void:
	if not _asked or _manager.busy:
		return
	_asked = false
	if _manager.game.get("steam_patch") == true:
		accepted.emit()
		return
	save(_manager.game_state_path, KEY, _before)
	_manager.show_error("That folder has no Steam version of Forces of Corruption with its patch. Choose the folder that contains GameData and corruption.")


## Writes one value of the native launcher's state file and keeps the others; null takes the value out.
static func save(path: String, key: String, value: Variant) -> bool:
	if path.is_empty() or DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var state: Dictionary = UpdateJsonFile.read(path)
	state["schema"] = "eawr-launcher/1"
	if value == null:
		state.erase(key)
	else:
		state[key] = value
	return UpdateJsonFile.write(path, state)

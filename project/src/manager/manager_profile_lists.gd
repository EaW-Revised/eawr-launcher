class_name ManagerProfileLists
extends RefCounted
## Carries manager-only presentation state across service-owned profile saves and copies.

var state: ManagerListState = ManagerListState.new()
var pending: Dictionary = {}
var _arguments: Variant = null
var copying: bool = false


func prepare_copy(source: Dictionary, target: String) -> void:
	copying = true
	pending = state.read(source)
	pending["id"] = target


func prepare_save(profile: Dictionary) -> void:
	# Keep the raw text local, including when a confirmation delayed this save.
	_arguments = profile.get("_arguments")
	profile.erase("_arguments")
	if not copying or pending.get("id") != profile.get("id"):
		copying = false
		pending = state.read(profile)


func saved(profile: Dictionary, names: LayerNames = null) -> bool:
	if pending.is_empty() or pending.get("id") != profile.get("id"):
		return true
	if state.write(pending, ManagerState.rows(profile.get("layers"))) != OK:
		state.warning = "The profile was saved, but its manager list state could not be saved."
	pending = {}
	copying = false
	var text: Variant = _arguments
	_arguments = null
	return not text is String or (names != null and names.set_launch_arguments(str(profile.get("id")), str(text)))

class_name ManagerProfileLists
extends RefCounted
## Carries manager-only presentation state across service-owned profile saves and copies.

var state: ManagerListState = ManagerListState.new()
var pending: Dictionary = {}
var copying: bool = false


func prepare_copy(source: Dictionary, target: String) -> void:
	copying = true
	pending = state.read(source)
	pending["id"] = target


func prepare_save(profile: Dictionary) -> void:
	LaunchFlags.drop_retired(profile)
	if not copying or pending.get("id") != profile.get("id"):
		copying = false
		pending = state.read(profile)


func saved(profile: Dictionary) -> void:
	if pending.is_empty() or pending.get("id") != profile.get("id"):
		return
	if state.write(pending, ManagerState.rows(profile.get("layers"))) != OK:
		state.warning = "The profile was saved, but its manager list state could not be saved."
	pending = {}
	copying = false

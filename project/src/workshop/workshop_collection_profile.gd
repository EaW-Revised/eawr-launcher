class_name WorkshopCollectionProfile
extends RefCounted
## Save installed roots through the service; retain unavailable rows in the existing manager sidecar.


static func incomplete(model: ManagerState) -> bool:
	for entry: Dictionary in ManagerState.rows(model.profile_lists.state.read(model.selected).get("layers")):
		if entry.get("collection_missing", false) == true:
			return true
	return false


## `entries` are in collection order, which is the order the list shows: the first is #1 at the top (the weakest), the
## last is at the bottom (the strongest). The stored order is strongest first, so it is saved the other way round.
static func save(model: ManagerModel, name: String, entries: Array[Dictionary]) -> void:
	if model.busy or name.strip_edges().is_empty() or entries.is_empty():
		return
	var profile: Dictionary = model._new_profile(name.strip_edges())
	profile["order_source"] = "player"
	var stored: Array[Dictionary] = entries.duplicate(true)
	stored.reverse()
	profile["layers"] = stored
	model.profile_lists.pending = profile.duplicate(true)
	profile["layers"] = ManagerListState.active_layers(profile)
	model.busy = true
	model._play_after_save = false
	model._send("profile.save", {"profile": profile})
	model.changed.emit()

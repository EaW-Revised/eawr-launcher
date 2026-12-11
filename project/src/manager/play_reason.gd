class_name PlayReason
extends RefCounted
## Why Play is greyed out, in the player's words (the tooltip of the disabled button).


static func text(model: ManagerModel, order_dirty: bool) -> String:
	if model.instances != null and model.instances.count() >= ManagerState.instance_limit(OS.get_name(), model.names.max_instances(), model.linux_supervisor):
		return "Instance limit reached."
	if model.instances != null and model.instances.primary_uncertain():
		return "Instance 1 is not verified. If its game is closed, clear the stale state first."
	if model.client.state != ModsServiceClient.State.READY:
		return "The mods service is not connected."
	if not model.loaded:
		return "Profiles are still loading."
	if model.busy:
		return "Working. Try again in a moment."
	if model.game_root().is_empty():
		return "Forces of Corruption was not found."
	if model.selected.is_empty():
		return "Pick or create a profile first."
	if order_dirty:
		return "Save or revert the load order first."
	var download: String = model.download_note()
	if not download.is_empty():
		return download
	if (model.instances == null or OS.get_name() == "Linux") and not model.game_profile.is_empty():
		return "A game is already starting or running."
	if model.selected_status != "ok":
		return "This profile has a problem (%s). %s" % [model.selected_status,
			"See the Load check tab." if AdvancedMode.on(model) else "Turn on Advanced mode and see the Load check tab."]
	if WorkshopCollectionProfile.incomplete(model):
		return "This collection is incomplete. Install the missing mods in Steam and import again, or remove them first."
	return "This profile cannot be launched yet."

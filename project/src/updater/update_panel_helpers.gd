class_name UpdatePanelHelpers
extends RefCounted
## Small helpers of the updates panel, kept apart so the panel stays under the file length cap.


static func is_staged(client: UpdateClient) -> bool:
	if UpdateImageFlow.active(client):
		return not client.staged_image.is_empty()
	return UpdateDowngrade.store_for(client).is_verified(client.folder_name())


## The private channel's kit list: one entry per kit the last check listed, the shown candidate selected.
static func fill_kits(picker: OptionButton, client: UpdateClient, private: bool, busy: bool) -> void:
	picker.clear()
	picker.visible = private and client.kits.size() > 1
	var selected: int = 0
	for index: int in client.kits.size():
		var kit: Dictionary = client.kits[index]
		picker.add_item("Private test kit %s%s" % [kit["version"], " (older than yours)" if UpdateData.flag(kit.get("older")) else ""])
		if str(kit["tag"]) == str(client.candidate.get("tag", "")):
			selected = index
	if picker.item_count > 0:
		picker.selected = selected
	picker.disabled = busy


## One yes/no question on `dialog`; only the last asked one is connected.
static func ask(dialog: ConfirmationDialog, question: String, on_yes: Callable, on_no: Callable) -> void:
	disconnect_all(dialog.confirmed)
	disconnect_all(dialog.canceled)
	dialog.dialog_text = question
	dialog.confirmed.connect(on_yes, CONNECT_ONE_SHOT)
	dialog.canceled.connect(on_no, CONNECT_ONE_SHOT)
	dialog.popup_centered()


static func disconnect_all(target: Signal) -> void:
	for connection: Dictionary in target.get_connections():
		var handler: Variant = connection["callable"]
		if handler is Callable:
			var callable: Callable = handler
			target.disconnect(callable)

class_name ManagerBanner
extends RefCounted
## The manager's message banner: wrapped text plus a Copy button; presentation only.


static func render(model: ManagerModel, banner: Label, unchecked: ConfirmationDialog, copy_button: Button, stale_button: Button) -> void:
	var downloading: String = model.download_note()
	banner.text = model.banner
	if not model.state_warning.is_empty():
		banner.text += ("\n" if not banner.text.is_empty() else "") + model.state_warning
	if not model.game_profile.is_empty():
		banner.text += ("\n" if not banner.text.is_empty() else "") + "Game starting or running: " + model.game_profile
	if not downloading.is_empty():
		if banner.text != downloading:
			banner.text += ("\n" if not banner.text.is_empty() else "") + downloading
		unchecked.hide()
	banner.visible = not banner.text.is_empty()
	banner.get_parent_control().visible = banner.visible
	copy_button.visible = banner.visible
	stale_button.visible = model.can_clear_game_state


## The banner text and the service line (with its diagnostics) on the clipboard.
static func copy(banner: Label, game: Label) -> void:
	var parts: PackedStringArray = PackedStringArray()
	for text: String in [banner.text, game.text]:
		if not text.is_empty():
			parts.append(text)
	DisplayServer.clipboard_set("\n".join(parts))

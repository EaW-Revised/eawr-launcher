class_name ManagerBanner
extends RefCounted
## The manager's message banner: wrapped text plus a Copy button; presentation only.


static func render(model: ManagerModel, banner: Label, unchecked: ConfirmationDialog, copy_button: Button, stale_button: Button) -> void:
	var downloading: String = model.download_note()
	banner.text = model.banner
	if not model.state_warning.is_empty():
		banner.text += ("\n" if not banner.text.is_empty() else "") + model.state_warning
	if not model.game_profile.is_empty():
		banner.text += ("\n" if not banner.text.is_empty() else "") + "Game starting or running: " + profile_label(model, model.game_profile)
	if not downloading.is_empty():
		if banner.text != downloading:
			banner.text += ("\n" if not banner.text.is_empty() else "") + downloading
		unchecked.hide()
	banner.visible = not banner.text.is_empty()
	banner.get_parent_control().visible = banner.visible
	NoticeStyle.apply(banner.get_parent_control(), NoticeStyle.ERROR if is_problem(model, banner.text) else NoticeStyle.PLAIN)
	copy_button.visible = banner.visible
	stale_button.visible = model.can_clear_game_state


## The profile's name (the raw id only when no profile carries it): the id is a file name, not something to read.
static func profile_label(model: ManagerModel, id: String) -> String:
	for profile: Dictionary in model.profiles:
		if str(profile.get("id", "")) == id and not str(profile.get("name", "")).is_empty():
			return str(profile["name"])
	return id


## Whether the banner shows the model's problem (a red bar).
static func is_problem(model: ManagerModel, text: String) -> bool:
	return not model.problem.is_empty() and text.begins_with(model.problem)


## The banner text (for a problem: its copy text, such as the error code and log path) and the service line.
static func copy(model: ManagerModel, banner: Label, game: Label) -> void:
	var parts: PackedStringArray = PackedStringArray()
	var shown: String = banner.text
	if is_problem(model, shown):
		shown = model.problem_copy + shown.substr(model.problem.length())
	for text: String in [shown, game.text]:
		if not text.is_empty():
			parts.append(text)
	DisplayServer.clipboard_set("\n".join(parts))


## Discovery and per-mod warnings, one per line; hidden when there are none.
static func render_warnings(model: ManagerModel, label: Label) -> void:
	var messages: PackedStringArray = PackedStringArray()
	for warning: Dictionary in model.discovery_warnings:
		messages.append("%s: %s" % [str(warning.get("code", "")), str(warning.get("message", ""))])
	for record: Dictionary in model.records:
		for warning: Dictionary in ManagerModel.rows(record.get("warnings")):
			messages.append("%s - %s: %s" % [model.layer_name(str(record.get("key", ""))),
				str(warning.get("code", "")), str(warning.get("message", ""))])
	label.text = "
".join(messages)
	label.visible = not messages.is_empty()

class_name ManagerBanner
extends RefCounted
## The manager's message banner: wrapped text plus a Copy button; presentation only.

## Share of the window height the warnings Details list may take; longer lists scroll inside it.
const DETAILS_HEIGHT_SHARE: float = 0.6
const DETAILS_WIDTH: int = 720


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


## Discovery and per-mod warnings under the found line: repeated codes collapse into one counted line (WarningLines),
## Details lists them all. The row is hidden when there are none.
static func render_warnings(model: ManagerModel, label: Label) -> void:
	var all: Array[Dictionary] = WarningLines.entries(model)
	var shown: PackedStringArray = WarningLines.lines(all)
	label.text = "\n".join(shown)
	label.get_parent_control().visible = not all.is_empty()
	var details: Button = label.get_node("../WarningDetails") as Button
	details.visible = shown.size() < all.size()
	details.set_meta("details", WarningLines.details(all))


## Opens the full warning list (every line, also the ones a counted line stands for).
static func show_warning_details(details: Button, dialog: AcceptDialog) -> void:
	fill_warning_details(details, dialog)
	dialog.popup_centered(Vector2i(DETAILS_WIDTH, 0))


## Puts the full list in the dialog's scroll area, sized to the list but never taller than DETAILS_HEIGHT_SHARE of
## the window: many warnings scroll instead of growing the dialog past the window.
static func fill_warning_details(details: Button, dialog: AcceptDialog) -> void:
	var scroll: ScrollContainer = dialog.get_node("Scroll") as ScrollContainer
	var text: Label = scroll.get_node("Text") as Label
	text.text = str(details.get_meta("details", ""))
	var lines: int = text.text.count("\n") + 2
	var cap: float = details_height_cap(details.get_viewport_rect().size.y)
	scroll.custom_minimum_size = Vector2(DETAILS_WIDTH - 40, minf(cap, lines * float(text.get_line_height())))


static func details_height_cap(window_height: float) -> float:
	return maxf(120.0, floorf(window_height * DETAILS_HEIGHT_SHARE))

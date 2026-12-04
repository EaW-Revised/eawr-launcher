class_name HeaderController
extends Node
## The main window's header: "Game <version>", the launcher version and release date line, the About button, the always-visible update strip, and the About panel.

var _updates: UpdatesPanel = null
var _about: AboutPanel = null
var _title: Label = null
var _subtitle: Label = null
var _button: Button = null
var _problem: Control = null
var _status: Label = null
var _hello: Dictionary = {}
## Opens a URL in the system browser; tests replace it.
var shell_open: Callable = OS.shell_open
var _state_text: String = ""


## Builds the strip (right under the header) and the About panel around `updates`. The nodes come from the main
## scene (`root`), by their unique names.
func setup(updates: UpdatesPanel, root: Control) -> void:
	_updates = updates
	_title = root.get_node("%TitleLabel") as Label
	_subtitle = root.get_node("%SubtitleLabel") as Label
	_button = root.get_node("%AboutButton") as Button
	_problem = root.get_node("%Problem") as Control
	_status = root.get_node("%StatusLabel") as Label
	var column: Control = root.get_node("Margin/Column") as Control
	var logo: TextureRect = root.get_node_or_null("Margin/Column/Header/Logo") as TextureRect
	if logo != null:
		logo.texture = AboutText.logo_texture()
	_title.text = AboutText.TITLE
	_subtitle.text = AboutText.subtitle("")
	_about = AboutPanel.new()
	add_child(_about)
	_about.bind(updates)
	var strip: UpdateStrip = UpdateStrip.new()
	strip.bind(updates)
	strip.notes_requested.connect(open_about)
	column.add_child(strip)
	column.move_child(strip, 2)
	_button.pressed.connect(open_about)
	_add_link_buttons(_button)
	updates.state_changed.connect(refresh)
	refresh()


## The public links sit in the header row right before About.
## They keep their whole labels; the row's minimum width follows them, never a clip.
func _add_link_buttons(about: Button) -> void:
	var row: Node = about.get_parent()
	var spot: int = about.get_index()
	for spec: Array in [["ReportBug", "Report a bug", EawrLinks.BUG_REPORT_URL], ["ShareIdea", "Share an idea", EawrLinks.IDEAS_URL], ["Discord", "Discord", EawrLinks.DISCORD_URL]]:
		var button: Button = Button.new()
		button.name = str(spec[0])
		button.text = str(spec[1])
		button.tooltip_text = "Opens Discord in your browser" if str(spec[0]) == "Discord" else EawrLinks.TOOLTIP
		button.size_flags_vertical = about.size_flags_vertical
		button.focus_mode = about.focus_mode
		var url: String = str(spec[2])
		button.pressed.connect(func() -> void: shell_open.call(url))
		row.add_child(button)
		row.move_child(button, spot)
		spot += 1


func show_hello(hello: Dictionary) -> void:
	_hello = hello
	_title.text = AboutText.game_title(hello)
	refresh()


## How the service connection stands. A healthy one is only in About; anything else gets a red line under the header.
func set_connection(state_word: String, title: String) -> void:
	_state_text = "connected to the EAWR mods service" if state_word == "ready" else title
	# A failed service shows as one red bar in the manager (ManagerState.show_service_down), not here as well.
	_problem.visible = state_word != "ready" and state_word != "connecting" and state_word != "error"
	_status.add_theme_color_override("font_color", Color.WHITE if state_word == "ready" else Color("e5534b"))


## The About panel, so the main window can wire its Remove leftover game folders button.
func about_panel() -> AboutPanel:
	return _about


func open_about() -> void:
	_about.show_info(_hello, _state_text, UpdateStripSnapshot.release_date(_updates))
	_about.popup_centered_clamped(Vector2i(640, 560), 0.9)
	DialogCentre.keep_centred(_about)


## The second line follows what the updates panel knows.
func refresh() -> void:
	_subtitle.text = AboutText.subtitle(UpdateStripSnapshot.release_date(_updates))

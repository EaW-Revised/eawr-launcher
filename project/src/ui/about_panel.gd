class_name AboutPanel
extends AcceptDialog
## About EAWR Mods: the versions and the connection, then everything about updates that used to sit in the
## header (the repeated strip, the switch, the channel, Check now, kits and the way back). The panel keeps one
## button of its own: Copy details.

const CAPTION_SIZE: int = 12
const CLEANUP_NOTE: String = "Deletes the folders of stopped extra game copies (their settings, logs and replays). Your saves, profiles and fonts stay."

## The player pressed Remove leftover game folders; the main window asks first and then does it.
signal cleanup_requested

var details_text: String = ""
## Opens a URL in the system browser; tests replace it.
var shell_open: Callable = OS.shell_open
var _values: Dictionary = {}
var _grid: GridContainer = GridContainer.new()
var _strip: UpdateStrip = UpdateStrip.new()


func bind(updates: UpdatesPanel) -> void:
	title = "About EAWR Mods"
	# v7 (as the zip clash dialog z3): no title bar above the bold heading; Close and Escape close it.
	borderless = true
	ok_button_text = "Close"
	min_size = Vector2i(640, 520)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)
	var heading: Label = Label.new()
	heading.text = "About EAWR Mods"
	heading.name = "Heading"
	heading.add_theme_font_override("font", heading.get_theme_font("bold_font", "RichTextLabel"))
	heading.add_theme_font_size_override("font_size", 18)
	column.add_child(heading)
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 24)
	column.add_child(_grid)
	column.add_child(_link_row())
	for row: String in ["Game", "Launcher", "Game build", "Service", "Protocol"]:
		var caption: Label = Label.new()
		caption.text = row
		caption.modulate = Color(1, 1, 1, 0.7)
		_grid.add_child(caption)
		var value: Label = Label.new()
		value.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.name = row.replace(" ", "") + "Value"
		value.add_theme_font_override("font", mono_font())
		value.add_theme_font_size_override("font_size", 14)
		_grid.add_child(value)
		_values[row] = value
	column.add_child(_caption("UPDATES"))
	_strip.bind(updates)
	column.add_child(_strip)
	column.add_child(updates)
	var cleanup: Button = Button.new()
	cleanup.name = "RemoveLeftoverFolders"
	cleanup.text = "Remove leftover game folders"
	cleanup.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cleanup.pressed.connect(cleanup_requested.emit)
	column.add_child(cleanup)
	var note: Label = Label.new()
	note.name = "RemoveLeftoverNote"
	note.text = CLEANUP_NOTE
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.modulate = Color(1, 1, 1, 0.7)
	column.add_child(note)
	add_button("Copy details", false, "copy")
	custom_action.connect(_on_action)


## Fills the rows from the service hello. `state_text` says how the service connection stands.
func show_info(hello: Dictionary, state_text: String, release_date: String) -> void:
	var release: String = UpdateData.text(hello.get("game_release", ""))
	var date_part: String = " (released %s)" % release_date if not release_date.is_empty() else ""
	_put("Game", (release + date_part) if not release.is_empty() else AboutText.UNKNOWN)
	_put("Launcher", ServiceProtocol.client_version())
	_put("Game build", AboutText.field(hello, "engine_build"))
	_put("Service", "%s - %s" % [AboutText.field(hello, "service_version"), state_text])
	var protocol: Dictionary = UpdateData.dict(hello.get("protocol", {}))
	_put("Protocol", "%s.%s" % [AboutText.field(protocol, "major"), AboutText.field(protocol, "minor")])
	details_text = AboutText.details(hello)


## Values in monospace as v7 (Consolas, then the usual Windows fallbacks).
static func mono_font() -> SystemFont:
	var font: SystemFont = SystemFont.new()
	font.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "Courier New", "monospace"])
	return font


func value_label(row: String) -> Label:
	var label: Label = _values[row]
	return label


func value_of(row: String) -> String:
	var label: Label = _values[row]
	return label.text


func refresh_strip() -> void:
	_strip.render()


func _put(row: String, text: String) -> void:
	var label: Label = _values[row]
	label.text = text


## Issue 119: Report a bug and Share an idea, boxed buttons under the version lines, both opening GitHub.
func _link_row() -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "LinkRow"
	row.add_theme_constant_override("separation", 8)
	for spec: Array in [["ReportBug", "Report a bug", EawrLinks.BUG_REPORT_URL], ["ShareIdea", "Share an idea", EawrLinks.IDEAS_URL]]:
		var button: Button = Button.new()
		button.name = str(spec[0])
		button.text = str(spec[1])
		button.tooltip_text = EawrLinks.TOOLTIP
		button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		var url: String = str(spec[2])
		button.pressed.connect(func() -> void: shell_open.call(url))
		row.add_child(button)
	return row


func _caption(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", CAPTION_SIZE)
	label.modulate = Color(1, 1, 1, 0.6)
	return label


func _on_action(action: StringName) -> void:
	if action == &"copy" and not details_text.is_empty():
		DisplayServer.clipboard_set(details_text)

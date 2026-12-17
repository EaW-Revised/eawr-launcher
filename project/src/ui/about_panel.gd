class_name AboutPanel
extends AcceptDialog
## About Revised Launcher: the versions and the connection. The panel keeps one button of its own: Copy details.
## Updates and the leftover game folders are in Preferences.

const SIZE: Vector2i = Vector2i(640, 360)
## Taller with the decoder credit, so both of its links show without scrolling.
const CREDIT_SIZE: Vector2i = Vector2i(640, 480)

## The folder the launcher ships in. A game that carries the movie decoder holds licenses/ffmpeg there.
var game_folder: String = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
var shell_open: Callable = OS.shell_open
var details_text: String = ""
var _values: Dictionary = {}
var _grid: GridContainer = GridContainer.new()
var _decoder_credit: VBoxContainer = VBoxContainer.new()


func bind() -> void:
	title = "About Revised Launcher"
	# v7 (as the zip clash dialog z3): no title bar above the bold heading; Close and Escape close it.
	borderless = true
	ok_button_text = "Close"
	min_size = SIZE
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	var column: VBoxContainer = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)
	var logo: TextureRect = TextureRect.new()
	logo.texture = AboutText.logo_texture()
	logo.custom_minimum_size = Vector2(48, 48)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(logo)
	var heading: Label = Label.new()
	heading.text = "About Revised Launcher"
	heading.name = "Heading"
	heading.add_theme_font_override("font", heading.get_theme_font("bold_font", "RichTextLabel"))
	heading.add_theme_font_size_override("font_size", 18)
	column.add_child(heading)
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 24)
	column.add_child(_grid)
	_decoder_credit.name = "DecoderCredit"
	column.add_child(_decoder_credit)
	_fill_decoder_credit()
	# No Protocol row (#98): the protocol version is a service detail; Copy details still carries it.
	for row: String in ["Game", "Launcher", "Game build", "Service"]:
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
	_decoder_credit.visible = DirAccess.dir_exists_absolute(game_folder.path_join("licenses/ffmpeg"))
	min_size = dialog_size()
	details_text = AboutText.details(hello) + AboutText.renderer(RenderBanner.read())


## The size the dialog opens at, known once show_info has run.
func dialog_size() -> Vector2i:
	return CREDIT_SIZE if _decoder_credit.visible else SIZE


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


## The line FFmpeg asks for, with its licence and source (LGPL 2.1).
func _fill_decoder_credit() -> void:
	var line: Label = Label.new()
	line.name = "DecoderText"
	line.text = ("This software uses libraries from the FFmpeg project under the LGPLv2.1. They play the game's movies; "
		+ "their licence and source come with the game, in licenses/ffmpeg and sources.")
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_decoder_credit.add_child(line)
	_add_link("FfmpegLicence", "FFmpeg licence (LGPL 2.1)", EawrLinks.FFMPEG_LICENCE_URL)
	_add_link("FfmpegSource", "FFmpeg source (8.1.4)", EawrLinks.FFMPEG_SOURCE_URL)


func _add_link(node_name: String, text: String, url: String) -> void:
	var link: LinkButton = LinkButton.new()
	link.name = node_name
	link.text = text
	link.tooltip_text = url
	link.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	link.pressed.connect(func() -> void: shell_open.call(url))
	_decoder_credit.add_child(link)


func _put(row: String, text: String) -> void:
	var label: Label = _values[row]
	label.text = text


func _on_action(action: StringName) -> void:
	if action == &"copy" and not details_text.is_empty():
		DisplayServer.clipboard_set(details_text)

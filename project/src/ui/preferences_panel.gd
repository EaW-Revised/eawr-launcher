class_name PreferencesPanel
extends AcceptDialog
## Preferences (game#10301): which program "Edit as patch" opens files with, then the settings that used to sit in
## About: updates (the repeated strip, the switch, the channel, Check now, kits and the way back) and the leftover
## game folders.

const CAPTION_SIZE: int = 12
const CLEANUP_NOTE: String = "Deletes the folders of stopped extra game copies (their settings, logs and replays). Your saves, profiles and fonts stay."
const NONE_CHOSEN: String = "none chosen"

## The player pressed Remove leftover game folders; the main window asks first and then does it.
signal cleanup_requested

## What "Open game data folder" opens; the main window points it at the launcher's own --user-data when it has one.
var data_folder: GameDataFolder = GameDataFolder.new()
var _settings: LayerNames = null
var _data_note: Label = Label.new()
var _strip: UpdateStrip = UpdateStrip.new()
var _default: CheckBox = CheckBox.new()
var _own: CheckBox = CheckBox.new()
var _choose: Button = Button.new()
var _program: Label = Label.new()
var _picker: FileDialog = FileDialog.new()


func bind(updates: UpdatesPanel, settings: LayerNames) -> void:
	_settings = settings
	title = "Preferences"
	# As About: no title bar above the bold heading; Close and Escape close it.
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
	heading.text = "Preferences"
	heading.name = "Heading"
	heading.add_theme_font_override("font", heading.get_theme_font("bold_font", "RichTextLabel"))
	heading.add_theme_font_size_override("font_size", 18)
	column.add_child(heading)
	column.add_child(_caption("EDIT FILES WITH"))
	_add_program_choice(column)
	column.add_child(_caption("UPDATES"))
	_strip.bind(updates)
	column.add_child(_strip)
	column.add_child(updates)
	column.add_child(_caption("GAME FOLDERS"))
	var open_data: Button = Button.new()
	open_data.name = "OpenGameDataFolder"
	open_data.text = "Open game data folder"
	open_data.tooltip_text = "Opens the folder with the game's logs and saves."
	open_data.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	open_data.pressed.connect(open_game_data_folder)
	column.add_child(open_data)
	_data_note.name = "GameDataNote"
	_data_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_data_note.modulate = Color(1, 1, 1, 0.7)
	_data_note.visible = false
	column.add_child(_data_note)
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
	_picker.access = FileDialog.ACCESS_FILESYSTEM
	_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_picker.use_native_dialog = true
	_picker.title = "Choose the program to edit files with"
	if OS.get_name() == "Windows":
		_picker.filters = PackedStringArray(["*.exe ; Programs"])
	_picker.file_selected.connect(choose_program)
	_picker.canceled.connect(show_choice)
	add_child(_picker)
	show_choice()


## Opens the game's data folder (logs and saves); says so in the panel when it is missing or will not open.
func open_game_data_folder() -> void:
	var problem: String = data_folder.open()
	_data_note.text = problem
	_data_note.visible = not problem.is_empty()


## Remembers the program; "" goes back to the system's default.
func choose_program(path: String) -> void:
	_settings.set_setting(ExternalOpen.SETTING, path)
	show_choice()


func show_choice() -> void:
	var chosen: String = ExternalOpen.program(_settings)
	_default.set_pressed_no_signal(chosen.is_empty())
	_own.set_pressed_no_signal(not chosen.is_empty())
	_program.text = NONE_CHOSEN if chosen.is_empty() else chosen.get_file()
	_program.tooltip_text = chosen


func refresh_strip() -> void:
	_strip.render()


func _add_program_choice(column: VBoxContainer) -> void:
	var group: ButtonGroup = ButtonGroup.new()
	_default.name = "SystemDefault"
	_default.text = "The system's text editor"
	_default.button_group = group
	_default.pressed.connect(func() -> void: choose_program(""))
	column.add_child(_default)
	var row: HBoxContainer = HBoxContainer.new()
	column.add_child(row)
	_own.name = "OwnProgram"
	_own.tooltip_text = "A program of your choice"
	_own.button_group = group
	_own.pressed.connect(func() -> void:
		if ExternalOpen.program(_settings).is_empty():
			_picker.popup_centered_ratio(0.75))
	row.add_child(_own)
	_choose.name = "ChooseProgram"
	_choose.text = "Choose a program…"
	_choose.pressed.connect(func() -> void: _picker.popup_centered_ratio(0.75))
	row.add_child(_choose)
	_program.name = "ProgramName"
	_program.mouse_filter = Control.MOUSE_FILTER_PASS
	_program.modulate = Color(1, 1, 1, 0.7)
	row.add_child(_program)


func _caption(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", CAPTION_SIZE)
	label.modulate = Color(1, 1, 1, 0.6)
	return label

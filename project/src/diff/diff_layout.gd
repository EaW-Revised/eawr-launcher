class_name DiffLayout
extends PanelContainer
## The controls of the diff window, top to bottom: path, change buttons and counts, the note, each side's heading, the
## text columns, what Edit as patch did, and the footer buttons.

var title: MiddleLabel = MiddleLabel.new()
var sides: HBoxContainer = HBoxContainer.new()
var other: MiddleOptionButton = MiddleOptionButton.new()
var used_name: MiddleLabel = MiddleLabel.new()
var bar: HBoxContainer = HBoxContainer.new()
var previous: Button = Button.new()
var next: Button = Button.new()
var count: RichTextLabel = RichTextLabel.new()
var comments: CheckBox = CheckBox.new()
var filter: LineEdit = LineEdit.new()
var note: Label = Label.new()
var panes: DiffPanes = DiffPanes.new()
var done: Label = Label.new()
var play_used: Button = Button.new()
var play_other: Button = Button.new()
var patch: Button = Button.new()
var filler: Control = Control.new()
var close: Button = Button.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)
	title.name = "Path"
	column.add_child(title)
	sides.name = "Sides"
	# The headings share the columns' width and gap, and stand right above them.
	sides.add_theme_constant_override("separation", 6)
	other.name = "Other"
	for half: Control in [other, used_name]:
		half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sides.add_child(half)
	used_name.name = "UsedName"
	column.add_child(bar)
	_add_button(bar, previous, "PreviousChange", "Previous change (Shift+F7)")
	_add_button(bar, next, "NextChange", "Next change (F7)")
	previous.shortcut = _key(KEY_F7, true)
	next.shortcut = _key(KEY_F7, false)
	count.name = "Count"
	count.bbcode_enabled = true
	count.fit_content = true
	count.autowrap_mode = TextServer.AUTOWRAP_OFF
	count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(count)
	comments.name = "Comments"
	comments.text = "Show comment changes"
	bar.add_child(comments)
	filter.name = "Filter"
	filter.placeholder_text = "Filter keys and texts"
	filter.custom_minimum_size.x = 260
	bar.add_child(filter)
	note.name = "Note"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(note)
	column.add_child(sides)
	panes.name = "Panes"
	column.add_child(panes)
	done.name = "Done"
	done.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	done.visible = false
	column.add_child(done)
	# Keeps the footer at the bottom when there are no text columns (a sound, a picture).
	filler.size_flags_vertical = Control.SIZE_EXPAND_FILL
	filler.visible = false
	column.add_child(filler)
	var foot: HBoxContainer = HBoxContainer.new()
	foot.size_flags_vertical = Control.SIZE_SHRINK_END
	column.add_child(foot)
	_add_button(foot, play_used, "PlayUsed", "Play used copy")
	_add_button(foot, play_other, "PlayOther", "Play other copy")
	_add_button(foot, patch, "EditAsPatch", "Edit as patch")
	var gap: Control = Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(gap)
	_add_button(foot, close, "Close", "Close")


static func _add_button(row: Node, button: Button, node_name: String, text: String) -> void:
	button.name = node_name
	button.text = text
	row.add_child(button)


static func _key(code: Key, shift: bool) -> Shortcut:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.shift_pressed = shift
	var shortcut: Shortcut = Shortcut.new()
	shortcut.events = [event]
	return shortcut

class_name FirstRunLayout
extends RefCounted
## The look of the first-run card, as in the owner's mock-up (v4 pictures 12-14, v6 13b): a centred "Welcome to Empire at War: Revised"
## card with three numbered steps. The step that is active (blue number and a blue outline) follows what the player has
## done: profile creation, adding a mod, then Play. As in v7 `guide()`, only the current step shows its controls; a
## waiting step is its number, title and one line.
## The controls themselves (name field, suggestion rows, buttons) are the scene's own nodes, moved into the steps.

const CARD_FILL: Color = Color("363636")
const CARD_EDGE: Color = Color("1c1c1c")
const ACTIVE: Color = Color("4a86c5")
const IDLE: Color = Color("454545")
const DIM: Color = Color(1, 1, 1, 0.6)

const STEP1_HELP: String = "Pick a name. A profile is one saved set of mods."
const STEP1_HELP_TICK: String = "Pick a name, or tick the suggested profiles below. A profile is one saved set of mods."

var active: int = 0 ## index of the highlighted step (0 = step 1)
var _owner: Node = null
var _blocks: Array[PanelContainer] = []
var _circles: Array[PanelContainer] = []
var _help1: Label = null
var _digits: Array[Label] = []
var _controls: Array[Array] = [] ## per step: the boxes holding its controls, shown only while it is the current step


## Rebuilds `first` (the scene's FirstRun container): the old text lines go, the controls move into the card.
func build(first: VBoxContainer) -> void:
	_owner = first.owner
	var new_profile: Control = first.get_node("%NewProfile")
	var name_step: Control = first.get_node("%NameStep")
	var picks_row: Control = first.get_node("PicksRow")
	for name: String in ["PicksName", "PicksSummary", "CreateFromPicks"]:
		(first.get_node("PicksRow/" + name) as Control).hide()
	var zip: Button = Button.new()
	zip.name = "AddFromZip"
	zip.unique_name_in_owner = true
	zip.text = "+ Add from zip…"
	picks_row.add_child(zip)
	var folder: Button = Button.new()
	folder.name = "GuideAddFolder"
	folder.unique_name_in_owner = true
	folder.text = "Add folder…"
	picks_row.add_child(folder)
	for old: String in ["Title", "Step2", "Step3"]:
		var line: Node = first.get_node_or_null(old)
		if line != null:
			first.remove_child(line)
			line.queue_free()
	for control: Control in [new_profile, name_step, picks_row]:
		first.remove_child(control)
	var center: CenterContainer = CenterContainer.new()
	center.name = "FirstRunCenter"
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	first.add_child(center)
	var card: PanelContainer = PanelContainer.new()
	card.name = "Card"
	card.custom_minimum_size = Vector2(800, 0)
	card.add_theme_stylebox_override("panel", _box(CARD_FILL, CARD_EDGE, 8, 20))
	center.add_child(card)
	var form: VBoxContainer = VBoxContainer.new()
	form.add_theme_constant_override("separation", 8)
	card.add_child(form)
	var logo: TextureRect = TextureRect.new()
	logo.texture = AboutText.logo_texture()
	logo.custom_minimum_size = Vector2(48, 48)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	form.add_child(logo)
	var title: Label = Label.new()
	title.name = "WelcomeTitle"
	title.text = "Welcome to Empire at War: Revised"
	title.add_theme_font_size_override("font_size", 24)
	form.add_child(title)
	form.add_child(_dim("Three quick steps to your first game."))
	_step(form, "1", "New profile", STEP1_HELP, [name_step], [new_profile])
	_step(form, "2", "Add a mod", "Pick from the mods already on this PC (Steam Workshop + game Mods folder), or add a zip or a folder.", [], [picks_row])
	var play: Button = Button.new()
	play.name = "GuidePlay"
	play.unique_name_in_owner = true
	play.text = "▶ PLAY"
	PlayStyle.apply(play)
	var review: Button = Button.new()
	review.name = "GuideReview"
	review.unique_name_in_owner = true
	review.text = "Review load order"
	review.hide()
	var retry: Button = Button.new()
	retry.name = "GuideRetry"
	retry.unique_name_in_owner = true
	retry.text = "Retry save"
	retry.hide()
	_step(form, "3", "Play", "Start Empire at War with your mods.", [retry, review], [play])
	show_active(0)


## Highlights the current step and marks earlier steps as done.
func show_active(step: int, _ready: bool = true) -> void:
	active = clampi(step - 1, 0, 2)
	for index: int in _blocks.size():
		var on: bool = index == active
		_digits[index].text = "✓" if index < active else str(index + 1)
		_blocks[index].add_theme_stylebox_override("panel", _box(Color(0, 0, 0, 0), ACTIVE if on else Color(0, 0, 0, 0), 6, 10, 1))
		_circles[index].add_theme_stylebox_override("panel", _circle(ACTIVE if on else (Color("3f8f56") if index < active else IDLE)))
		_blocks[index].modulate = Color.WHITE if on else Color(1, 1, 1, 0.45)
		for holder: Control in _controls[index]:
			holder.visible = on


## Step 1's line mentions ticking only when there are tick rows (more than one suggestion; owner 09:53).
func show_tick_help(several: bool) -> void:
	_help1.text = STEP1_HELP_TICK if several else STEP1_HELP


## `side` controls sit at the right edge of the step row, as in the mock-up; `controls` go under the text.
func _step(form: VBoxContainer, number: String, title: String, help: String, controls: Array[Control], side: Array[Control] = []) -> void:
	var block: PanelContainer = PanelContainer.new()
	block.name = "Step" + number
	form.add_child(block)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	block.add_child(row)
	var circle: PanelContainer = PanelContainer.new()
	circle.custom_minimum_size = Vector2(34, 34)
	circle.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var digit: Label = Label.new()
	digit.text = number
	digit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	digit.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	circle.add_child(digit)
	_digits.append(digit)
	row.add_child(circle)
	var body: VBoxContainer = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 4)
	row.add_child(body)
	var heading: Label = Label.new()
	heading.text = title
	heading.add_theme_font_size_override("font_size", 18)
	body.add_child(heading)
	var text: Label = _dim(help)
	text.name = "Step%sHelp" % number
	if number == "1":
		_help1 = text
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(text)
	var under: VBoxContainer = VBoxContainer.new()
	under.name = "Step%sControls" % number
	under.add_theme_constant_override("separation", 4)
	body.add_child(under)
	for control: Control in controls:
		under.add_child(control)
		_own(control)
	var beside: HBoxContainer = HBoxContainer.new()
	beside.name = "Step%sButtons" % number
	beside.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(beside)
	for control: Control in side:
		beside.add_child(control)
		_own(control)
	_blocks.append(block)
	_circles.append(circle)
	var holders: Array[Control] = [under, beside]
	_controls.append(holders)


## Moving a node out of and into the tree clears its owner, and the scene's %unique names need it.
func _own(node: Node) -> void:
	node.owner = _owner
	for child: Node in node.get_children():
		_own(child)


static func _dim(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.modulate = DIM
	return label


static func _box(fill: Color, edge: Color, radius: int, margin: int, width: int = 1) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(width)
	box.set_corner_radius_all(radius)
	box.set_content_margin_all(float(margin))
	return box


static func _circle(fill: Color) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(17)
	return box

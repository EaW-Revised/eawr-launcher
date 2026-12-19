class_name FirstRunCard
extends RefCounted
## The first-run card, shown while the player creates their first profile (Unmodded FoC does not count).
## Step 1: `New profile…` opens a name field and `Create profile`; with several suggestions they are plain tick rows under
## the field and the button counts them (`Create 2 profiles`). Unmodded FoC needs no step: it is in the Profile picker.
## Step 2: "Add from Steam" picks, numbered in load order, turned into one profile. Step 3: Play, which is the
## normal green button once the profile exists, with the remaining steps shown in a compact guide.

const DEFAULT_NAME: String = "My first profile"
const SCROLL_ABOVE: int = 6 ## tick rows: no scroll container up to this many, a scrolling box above
const ROW_HEIGHT: int = 28
const SCROLL_HEIGHT: int = 210 ## six rows (a row is 28 px plus the 7 px gap)

var picks: FirstRunPicks = FirstRunPicks.new()
var picker: FirstRunPicker = FirstRunPicker.new()
var layout: FirstRunLayout = FirstRunLayout.new()
var _model: ManagerModel
var _suggested: VBoxContainer
var _new: Button
var _name_step: VBoxContainer
var _cancel: Button
var _scroll: ScrollContainer
var _first_name: LineEdit
var _error: Label
var _create: Button
var _edited: bool = false ## the player typed in the name field: stop following the ticked row
var _name: LineEdit
var _add: Button
var _zip: Button
var _folder: Button
var _zip_import: ZipImportController
var _summary: Label
var _from_picks: Button
var _suggestions: Array[Dictionary] = []


func bind(screen: Control, model: ManagerModel) -> void:
	_model = model
	layout.build(screen.get_node("%FirstRun") as VBoxContainer)
	_suggested = screen.get_node("%Suggested") as VBoxContainer
	_scroll = screen.get_node("%SuggestedScroll") as ScrollContainer
	_new = screen.get_node("%NewProfile") as Button
	_name_step = screen.get_node("%NameStep") as VBoxContainer
	_cancel = screen.get_node("%CancelName") as Button
	_first_name = screen.get_node("%FirstName") as LineEdit
	_error = screen.get_node("%NameError") as Label
	_create = screen.get_node("%Create") as Button
	_name = screen.get_node("%PicksName") as LineEdit
	_add = screen.get_node("%AddFromSteam") as Button
	_zip = screen.get_node("%AddFromZip") as Button
	_folder = screen.get_node("%GuideAddFolder") as Button
	_zip_import = screen.get_node("ZipImport") as ZipImportController
	_zip_import.availability_changed.connect(update)
	_summary = screen.get_node("%PicksSummary") as Label
	_from_picks = screen.get_node("%CreateFromPicks") as Button
	picks.chains = ChainParents.shipped()
	PrimaryStyle.apply(_create)
	_error.add_theme_color_override("font_color", Color("e8836b"))
	_first_name.text_changed.connect(func(_text: String) -> void:
		_edited = true
		_error.hide()
		update())
	_create.pressed.connect(_create_selected)
	_new.pressed.connect(open_name_step)
	_cancel.pressed.connect(close_name_step)
	_first_name.text_submitted.connect(func(_text: String) -> void: _create_selected())
	_name.text_changed.connect(func(_text: String) -> void: update())
	_add.pressed.connect(func() -> void:
		picker.icons = (screen.get_node("%LoadOrder") as LoadOrderEditor).extras.icons
		picker.open(_model, picks.keys_low_to_high(), picks.chains, _add))
	_zip.pressed.connect(_zip_import.request)
	_folder.pressed.connect(func() -> void: (screen.get_node("ManualFolders") as ManualFolderController).request())
	_from_picks.pressed.connect(_create_from_picks)
	picker.accepted.connect(func(keys: Array[String]) -> void:
		var order: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
		# `keys` run from the lowest number to the highest; each one goes to the bottom, so the last is the strongest.
		for key: String in keys:
			for record: Dictionary in _model.records:
				if str(record.get("key", "")) == key:
					order.add_layer(record)
		update())
	screen.add_child(picker)


## `New profile…`: the name field and `Create profile` take the button's place.
func open_name_step() -> void:
	_new.hide()
	_name_step.show()
	_error.hide()
	_first_name.grab_focus()
	_first_name.select_all()


func close_name_step() -> void:
	_name_step.hide()
	_new.show()
	_error.hide()
	_new.grab_focus()


func name_step_open() -> bool:
	return _name_step.visible


func render() -> void:
	var items: Array[Dictionary] = _model.suggestions()
	if items != _suggestions:
		_suggestions = items
		for old: Node in _suggested.get_children():
			_suggested.remove_child(old)
			old.queue_free()
		for index: int in items.size():
			var box: CheckBox = CheckBox.new()
			box.name = "Suggestion%d" % index
			box.text = str(items[index].get("label", items[index].get("name", "")))
			box.button_pressed = false
			box.custom_minimum_size = Vector2(0, ROW_HEIGHT)
			box.toggled.connect(func(_on: bool) -> void:
				_follow_row()
				update())
			_suggested.add_child(box)
		_first_name.text = DEFAULT_NAME
		_edited = false
	_forget_missing()
	update()


## Ticked suggestion rows, in list order.
func _ticked() -> Array[int]:
	var found: Array[int] = []
	for index: int in _suggested.get_child_count():
		if (_suggested.get_child(index) as CheckBox).button_pressed:
			found.append(index)
	return found


## One ticked row: the name field shows its name until the player types their own (no row: the default name).
func _follow_row() -> void:
	var ticked: Array[int] = _ticked()
	if not _edited and ticked.size() == 1:
		_first_name.text = str(_suggestions[ticked[0]].get("label", _suggestions[ticked[0]].get("name", "")))
	elif not _edited and ticked.is_empty():
		_first_name.text = DEFAULT_NAME
	elif not _edited:
		_first_name.text = "" # several ticked: each profile takes its mod's name
	_error.hide()


## The tick rows the keyboard can reach (none with a single suggestion: the list is hidden).
func focus_controls() -> Array[Control]:
	var found: Array[Control] = []
	if _name_step.visible and _scroll.visible:
		for box: Node in _suggested.get_children():
			found.append(box as Control)
	return found


## Enables the buttons that can act now.
func update() -> void:
	var ticked: Array[int] = _ticked()
	var ready: bool = not _model.busy and not _model.game_root().is_empty()
	var step_ready: bool = not _model.user_profiles().is_empty()
	var several: bool = _suggestions.size() > 1
	_scroll.visible = several
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if _suggestions.size() > SCROLL_ABOVE else ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(0, SCROLL_HEIGHT) if _suggestions.size() > SCROLL_ABOVE else Vector2.ZERO
	_first_name.editable = ticked.size() <= 1
	_first_name.placeholder_text = "Profile name" if ticked.size() <= 1 else "Each profile gets its mod's name"
	_create.text = "Create %d profiles" % ticked.size() if ticked.size() > 1 else "Create profile"
	_create.disabled = not ready
	_new.disabled = not ready
	_add.disabled = not ready or not step_ready
	_zip.disabled = not step_ready or not _zip_import.unavailable_reason().is_empty()
	_zip.tooltip_text = "Create a profile first." if not step_ready else _zip_import.unavailable_reason()
	_folder.disabled = _add.disabled
	_folder.tooltip_text = "Create a profile first." if not step_ready else "A mod's folder, or a steamapps folder with Workshop mods copied from another computer."
	layout.show_active(_model.guide_step, step_ready)
	layout.show_tick_help(several)
	_summary.text = "No mods picked yet" if picks.size() == 0 else "%d mod%s picked" % [picks.size(), "" if picks.size() == 1 else "s"]
	_name.editable = step_ready
	_from_picks.disabled = not step_ready or not ready or picks.size() == 0 or _name.text.strip_edges().is_empty()
	_from_picks.tooltip_text = "Create a profile first." if not step_ready else ("" if not _from_picks.disabled else _from_picks_reason(ready))


func _from_picks_reason(ready: bool) -> String:
	if not ready:
		return "Waiting for the game and the service."
	if picks.size() == 0:
		return "Pick at least one mod with Add from Steam."
	return "Enter a profile name."


func _forget_missing() -> void:
	var present: Array[String] = []
	for key: String in picks.keys_low_to_high():
		for record: Dictionary in _model.records:
			if str(record.get("key", "")) == key:
				present.append(key)
				break
	if present.size() != picks.size() and _model.discovery_complete:
		picks.set_keys(present)


func _create_selected() -> void:
	var chosen: Array[Dictionary] = []
	var ticked: Array[int] = _ticked()
	for index: int in ticked:
		chosen.append(_suggestions[index].duplicate())
	if ticked.size() <= 1:
		var typed: String = _first_name.text.strip_edges()
		if typed.is_empty():
			_say("Enter a profile name.")
			return
		if chosen.is_empty():
			chosen.append({"name": typed, "leaf": ""})
		chosen[0]["name"] = typed
	for item: Dictionary in chosen:
		if _taken(str(item.get("name", ""))):
			_say("A profile named “%s” already exists. Pick another name." % str(item.get("name", "")))
			return
	_error.hide()
	_model.create(chosen)


func _say(message: String) -> void:
	_error.text = message
	_error.show()
	_first_name.grab_focus()


func _taken(profile_name: String) -> bool:
	for profile: Dictionary in _model.profiles:
		if str(profile.get("name", "")).strip_edges().to_lower() == profile_name.strip_edges().to_lower():
			return true
	return false


func _create_from_picks() -> void:
	var layers: Array[Dictionary] = []
	for key: String in picks.keys_top_first():
		var root_path: String = ""
		for record: Dictionary in _model.records:
			if str(record.get("key", "")) == key:
				root_path = str(record.get("root", ""))
		layers.append({"key": key, "root": root_path})
	_model.create_from_picks(_name.text.strip_edges(), layers)

class_name FirstRunCard
extends RefCounted
## The first-run card, shown only while no profile exists. Step 1: suggested profiles (Create selected / Skip).
## Step 2: "Add from Steam" picks, numbered in load order, turned into one profile. Step 3: Play, which is the
## normal green button once the profile exists (the card is gone by then).

const DEFAULT_NAME: String = "My first profile"

var picks: FirstRunPicks = FirstRunPicks.new()
var picker: FirstRunPicker = FirstRunPicker.new()
var layout: FirstRunLayout = FirstRunLayout.new()
var _model: ManagerModel
var _suggested: Tree
var _create: Button
var _skip: Button
var _name: LineEdit
var _add: Button
var _zip: Button
var _zip_import: ZipImportController
var _summary: Label
var _from_picks: Button
var _suggestions: Array[Dictionary] = []


func bind(screen: Control, model: ManagerModel) -> void:
	_model = model
	layout.build(screen.get_node("%FirstRun") as VBoxContainer)
	_suggested = screen.get_node("%Suggested") as Tree
	_create = screen.get_node("%Create") as Button
	_skip = screen.get_node("%Skip") as Button
	_name = screen.get_node("%PicksName") as LineEdit
	_add = screen.get_node("%AddFromSteam") as Button
	_zip = screen.get_node("%AddFromZip") as Button
	_zip_import = screen.get_node("ZipImport") as ZipImportController
	_zip_import.availability_changed.connect(update)
	_summary = screen.get_node("%PicksSummary") as Label
	_from_picks = screen.get_node("%CreateFromPicks") as Button
	picks.chains = ChainParents.shipped()
	_suggested.set_column_title(0, "Suggested profile")
	_suggested.set_column_title(1, "Leaf key")
	_suggested.item_edited.connect(update)
	_create.pressed.connect(_create_selected)
	_skip.pressed.connect(model.skip)
	_name.text_changed.connect(func(_text: String) -> void: update())
	_add.pressed.connect(func() -> void:
		picker.icons = (screen.get_node("%LoadOrder") as LoadOrderEditor).extras.icons
		picker.open(_model, picks.keys_low_to_high(), picks.chains, _add))
	_zip.pressed.connect(_zip_import.request)
	_from_picks.pressed.connect(_create_from_picks)
	picker.accepted.connect(func(keys: Array[String]) -> void:
		picks.set_keys(keys)
		update())
	screen.add_child(picker)


func render() -> void:
	var items: Array[Dictionary] = _model.suggestions()
	if items != _suggestions:
		_suggestions = items
		_suggested.clear()
		var root: TreeItem = _suggested.create_item()
		for suggestion: Dictionary in items:
			var row: TreeItem = _suggested.create_item(root)
			row.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
			row.set_editable(0, true)
			row.set_checked(0, true)
			row.set_text(0, str(suggestion.get("label", suggestion.get("name", ""))))
			row.set_text(1, str(suggestion.get("leaf", "")))
	_forget_missing()
	update()


## Enables the buttons that can act now.
func update() -> void:
	var any_selected: bool = false
	var root: TreeItem = _suggested.get_root()
	if root != null:
		var row: TreeItem = root.get_first_child()
		while row != null:
			any_selected = any_selected or row.is_checked(0)
			row = row.get_next()
	var ready: bool = not _model.busy and not _model.game_root().is_empty()
	var step_ready: bool = not _model.profiles.is_empty()
	_create.disabled = not ready or not any_selected
	_skip.disabled = _model.busy
	_add.disabled = not ready or not step_ready
	_zip.disabled = not step_ready or not _zip_import.unavailable_reason().is_empty()
	_zip.tooltip_text = "Create a profile first." if not step_ready else _zip_import.unavailable_reason()
	layout.show_active(picks.size(), step_ready)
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
	var row: TreeItem = _suggested.get_root().get_first_child()
	var index: int = 0
	while row != null:
		if row.is_checked(0):
			chosen.append(_suggestions[index])
		index += 1
		row = row.get_next()
	_model.create(chosen)


func _create_from_picks() -> void:
	var layers: Array[Dictionary] = []
	for key: String in picks.keys_top_first():
		var root_path: String = ""
		for record: Dictionary in _model.records:
			if str(record.get("key", "")) == key:
				root_path = str(record.get("root", ""))
		layers.append({"key": key, "root": root_path})
	_model.create_from_picks(_name.text.strip_edges(), layers)

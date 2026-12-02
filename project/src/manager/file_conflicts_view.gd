class_name FileConflictsView
extends VBoxContainer
## Informational file table; filters and cursors are sent unchanged to the service.

@export var contributions: bool = false

var model: ManagerModel
var files: FileConflictsModel
var _controls_key: String = ""
var _layer_key: String = ""
var _row_items: Array[Dictionary] = []

@onready var _status: Label = %ConflictStatus
@onready var _layer: MiddleOptionButton = %ConflictLayer
@onready var _role: OptionButton = %ConflictRole
@onready var _type: LineEdit = %ConflictType
@onready var _path: LineEdit = %ConflictPath
@onready var _only: CheckBox = %OnlyConflicts
@onready var _identical: CheckBox = %HideIdentical
@onready var _apply: Button = %ApplyConflicts
@onready var _refresh: Button = %RefreshConflicts
@onready var _run: Button = %ConflictsLoadCheck
@onready var _previous: Button = %PreviousConflicts
@onready var _next: Button = %NextConflicts
@onready var _table: Tree = %ConflictRows
@onready var _details: TextEdit = %ConflictDetails


func bind(state: ManagerModel) -> void:
	model = state
	files = model.file_contributions if contributions else model.file_conflicts
	files.changed.connect(render)
	_apply.pressed.connect(_apply_filters)
	_type.text_submitted.connect(func(_value: String) -> void: _apply_filters())
	_path.text_submitted.connect(func(_value: String) -> void: _apply_filters())
	_refresh.pressed.connect(files.refresh)
	_previous.pressed.connect(files.previous_page)
	_next.pressed.connect(files.next_page)
	_run.pressed.connect(func() -> void:
		if files.can_query() and not model.busy:
			model.load_check.run())
	_table.columns = 4
	var titles: Array[String] = ["Path", "Winner", "Losers / also in", "Identical"]
	if contributions:
		titles = ["Path", "Contribution", "Winner when overridden", "Source"]
	_role.visible = not contributions
	_only.visible = not contributions
	_identical.visible = not contributions
	_layer.tooltip_text = "Mod whose files are listed" if contributions else _layer.tooltip_text
	for column: int in titles.size():
		_table.set_column_title(column, titles[column])
		_table.set_column_expand(column, column != 1 if contributions else column != 3)
		_table.set_column_custom_minimum_width(column, 220 if column == 0 else 90)
	_table.item_selected.connect(_show_details)
	_role.add_item("Either")
	_role.add_item("Winner")
	_role.add_item("Loser")
	render()


func render() -> void:
	if files == null:
		return
	_sync_controls()
	_status.text = files.note
	_run.visible = files.available() and files.requires_loadcheck
	_run.disabled = not files.can_query() or model.busy or not model.load_check.available()
	_apply.disabled = not files.can_query()
	_refresh.disabled = not files.can_query() or files.pending
	_previous.disabled = not files.can_query() or files.pending or files.page == 0
	_next.disabled = not files.can_query() or files.pending or files.next_cursor.is_empty() or files.page + 1 >= FileConflictsModel.MAX_PAGES
	for control: Control in [_layer, _role, _only, _identical]:
		control.set("disabled", not files.can_query())
	_type.editable = files.can_query()
	_path.editable = files.can_query()
	_row_items = files.rows
	_table.clear()
	_details.text = "Select a path to inspect its service-provided candidates."
	var root: TreeItem = _table.create_item()
	for index: int in _row_items.size():
		var item: Dictionary = _row_items[index]
		var row: TreeItem = _table.create_item(root)
		row.set_metadata(0, index)
		row.set_text(0, str(item.get("path", "")))
		row.set_tooltip_text(0, str(item.get("path", "")))
		if contributions:
			_contribution_row(row, item)
			continue
		row.set_text(1, _candidate_label(ManagerState.object(item.get("winner"))))
		var losers: PackedStringArray = PackedStringArray()
		var own_copies: PackedStringArray = PackedStringArray()
		var winner_layer: String = str(ManagerState.object(item.get("winner")).get("layer", ""))
		var candidates: Array[Dictionary] = ManagerState.rows(item.get("candidates"))
		for candidate: Dictionary in candidates.slice(1):
			if not winner_layer.is_empty() and str(candidate.get("layer", "")) == winner_layer:
				own_copies.append(_candidate_label(candidate))
			else:
				losers.append(_candidate_label(candidate))
		var tooltip: PackedStringArray = losers.duplicate()
		if not own_copies.is_empty():
			losers.append("%d %s from the same mod (see details)" % [own_copies.size(), "copy" if own_copies.size() == 1 else "copies"])
			tooltip.append_array(own_copies)
		row.set_text(2, "; ".join(losers))
		row.set_tooltip_text(2, "\n".join(tooltip))
		row.set_text(3, "yes" if item.get("identical", false) == true else "no")


func _sync_controls() -> void:
	var key: String = files.profile_id + JSON.stringify(files.filters)
	if key != _controls_key:
		_controls_key = key
		var roles: Array[String] = ["either", "winner", "loser"]
		_role.select(roles.find(str(files.filters.get("role", "either"))))
		_type.text = str(files.filters.get("type", ""))
		_path.text = str(files.filters.get("path", ""))
		var only_conflicts: bool = files.filters.get("conflicts_only", true) == true
		var hide_identical: bool = files.filters.get("hide_identical", false) == true
		_only.set_pressed_no_signal(only_conflicts)
		_identical.set_pressed_no_signal(hide_identical)
		_layer_key = ""
	var layer_key: String = files.profile_id + JSON.stringify(files.layers) + str(files.filters.get("layer", ""))
	if layer_key == _layer_key:
		return
	_layer_key = layer_key
	var selected: String = str(files.filters.get("layer", ""))
	_layer.clear()
	if not contributions:
		_layer.add_item("Any mod")
		_layer.set_item_metadata(0, "")
	var keys: PackedStringArray = PackedStringArray()
	for info: Dictionary in files.layers:
		keys.append(str(info.get("key", "")))
	for info: Dictionary in ManagerState.rows(model.selected.get("layers")):
		var id: String = str(info.get("key", ""))
		if not keys.has(id):
			keys.append(id)
	if not selected.is_empty() and not keys.has(selected):
		keys.append(selected)
	for id: String in keys:
		var index: int = _layer.item_count
		_layer.add_item(_layer_name(id))
		_layer.set_item_metadata(index, id)
		if id == selected:
			_layer.select(index)
	_layer.refit()


func _apply_filters() -> void:
	if not files.can_query():
		return
	var roles: Array[String] = ["either", "winner", "loser"]
	files.apply_filters({"layer": str(_layer.get_item_metadata(_layer.selected)), "role": roles[_role.selected],
		"type": _type.text.strip_edges(), "path": _path.text, "conflicts_only": _only.button_pressed,
		"hide_identical": _identical.button_pressed})


func _contribution_row(row: TreeItem, item: Dictionary) -> void:
	var key: String = str(files.filters.get("layer", ""))
	for candidate: Dictionary in ManagerState.rows(item.get("candidates")):
		if str(candidate.get("layer", "")) != key:
			continue
		var role: String = str(candidate.get("role", ""))
		row.set_text(1, role)
		if role == "lose":
			row.set_text(2, _candidate_label(ManagerState.object(item.get("winner"))))
		row.set_text(3, _candidate_label(candidate))
		row.set_tooltip_text(3, _candidate_label(candidate))
		return


func _layer_name(key: String) -> String:
	if key == "expansion":
		return "Forces of Corruption"
	if key == "base":
		return "Empire at War"
	return model.layer_name(key)


func _candidate_label(candidate: Dictionary) -> String:
	return "%s — %s: %s" % [_layer_name(str(candidate.get("layer", ""))),
		str(candidate.get("origin", "")), str(candidate.get("source", ""))]


func _show_details() -> void:
	var selected: TreeItem = _table.get_selected()
	if selected == null:
		return
	var index: int = int(str(selected.get_metadata(0)))
	if index < 0 or index >= _row_items.size():
		return
	var item: Dictionary = _row_items[index]
	var text: PackedStringArray = PackedStringArray([str(item.get("path", ""))])
	for candidate: Dictionary in ManagerState.rows(item.get("candidates")):
		text.append("%s (%s) — %s bytes" % [_candidate_label(candidate), str(candidate.get("role", "")), CountText.whole(candidate.get("size", 0))])
		text.append("SHA-256: " + (str(candidate["sha256"]) if candidate.get("sha256") is String else "not calculated for a sole provider"))
		if candidate.get("identical_to_winner", false) == true:
			text.append("Identical to winner")
	_details.text = "\n".join(text)


func focus_controls() -> Array[Control]:
	var controls: Array[Control] = [_layer, _role, _type, _path, _only, _identical, _apply, _refresh, _table, _details, _previous, _next]
	if contributions:
		for control: Control in [_role, _only, _identical]:
			controls.erase(control)
	if _run.visible:
		controls.append(_run)
	return controls

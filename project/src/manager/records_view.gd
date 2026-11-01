class_name RecordsView
extends VBoxContainer
## Displays only the rows and classification supplied by the service.

var manager: ManagerModel
var records: RecordsModel
var _started: bool = false
var _profile: String = ""
var _items: Array[Dictionary] = []

const HOW_COLORS: Dictionary = {
	"own": Color(0.5, 0.9, 0.5), "overridden": Color(1.0, 0.7, 0.4), "inherited": Color(0.6, 0.8, 1.0),
	"merged": Color(0.8, 0.7, 1.0), "added": Color(0.4, 1.0, 0.8), "dropped": Color(1.0, 0.4, 0.4),
}

@onready var _status: Label = %RecordsStatus
@onready var _counts: Label = %RecordsCounts
@onready var _objects: Tree = %RecordObjects
@onready var _tags: Tree = %RecordTags
@onready var _previous: Button = %PreviousRecords
@onready var _next: Button = %NextRecords
@onready var _cancel: Button = %CancelRecords
@onready var _refresh: Button = %RefreshRecords
@onready var _progress: ProgressBar = %RecordsProgress
@onready var _variant: CheckBox = %RecordVariant
@onready var _matches: Label = %RecordsMatches
@onready var _object_search: LineEdit = %ObjectSearch
@onready var _tag_search: LineEdit = %TagSearch
@onready var _layer_filter: OptionButton = %LayerFilter
@onready var _same_tag: CheckBox = %SameTagFilter
@onready var _dropped: CheckBox = %DroppedFilter
@onready var _clear: Button = %ClearFilters
@onready var _delay: Timer = %FilterDelay
var _restoring: bool = false
var _layer_items: Array[String] = []


func bind(state: ManagerModel) -> void:
	manager = state
	records = RecordsModel.new(state.client)
	records.changed.connect(render)
	_refresh.pressed.connect(records.refresh)
	_variant.toggled.connect(func(_expanded: bool) -> void: _render_tags())
	_cancel.pressed.connect(records.cancel)
	_previous.pressed.connect(records.previous_page)
	_next.pressed.connect(records.next_page)
	_object_search.text_changed.connect(func(_text: String) -> void: _delay.start())
	_tag_search.text_changed.connect(func(_text: String) -> void: _delay.start())
	_object_search.text_submitted.connect(func(_text: String) -> void: _apply_filters())
	_tag_search.text_submitted.connect(func(_text: String) -> void: _apply_filters())
	_object_search.gui_input.connect(_search_key)
	_tag_search.gui_input.connect(_search_key)
	_delay.timeout.connect(_apply_filters)
	_layer_filter.item_selected.connect(func(_index: int) -> void: _apply_filters())
	_same_tag.toggled.connect(func(_on: bool) -> void: _apply_filters())
	_dropped.toggled.connect(func(_on: bool) -> void: _apply_filters())
	_clear.pressed.connect(clear_filters)
	_objects.columns = 4
	var titles: Array[String] = ["Object", "Type", "Category", "Defining layers"]
	for i: int in 4:
		_objects.set_column_title(i, titles[i])
	_objects.item_selected.connect(_selected)
	render()


func sync(blocked: bool) -> void:
	var profile: String = str(manager.selected.get("id", ""))
	if profile != _profile:
		_profile = profile
		_started = false
		_reset_inputs()
	if blocked:
		_started = false
	var supported: bool = records.available()
	var tabs: TabContainer = get_parent() as TabContainer
	tabs.set_tab_hidden(get_index(), not supported)
	records.sync(manager.selected, blocked)
	if supported and not blocked and not profile.is_empty() and is_visible_in_tree() and not _started:
		_started = true
		records.refresh()


func render() -> void:
	if records == null:
		return
	_status.text = records.note
	_counts.text = _counts_text()
	_progress.visible = records.pending
	_progress.value = maxf(records.progress, 0.0) * 100.0
	_cancel.disabled = not records.pending
	_previous.disabled = records.pending or records.page == 0
	_next.disabled = records.pending or records.next_cursor.is_empty()
	_refresh.disabled = records.pending
	_clear.disabled = not records.filters_active() and not _inputs_dirty()
	_update_layers()
	_matches.text = _matches_text()
	_items = records.rows
	_objects.clear()
	var root: TreeItem = _objects.create_item()
	for i: int in _items.size():
		var data: Dictionary = _items[i]
		var item: TreeItem = _objects.create_item(root)
		item.set_metadata(0, i)
		item.set_text(0, str(data.get("id", "")))
		item.set_text(1, str(data.get("type", "")))
		item.set_text(2, str(data.get("category", "")))
		var layers: Array = data.get("layers", []) if data.get("layers") is Array else []
		item.set_text(3, ", ".join(PackedStringArray(layers.map(func(v: Variant) -> String: return str(v)))) if not layers.is_empty() else "(none: removed)")
		if RecordsModel.row_key(data) == records.selected_key:
			_restoring = true
			item.select(0)
			_restoring = false
	_render_tags()


func _counts_text() -> String:
	if records.counts.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	for how: String in ["own", "overridden", "inherited", "merged", "added", "dropped"]:
		parts.append("%s %s" % [RecordTable.how_text(how), str(records.counts.get(how, 0))])
	return "Tag rows of matching records: " + " · ".join(parts)


func _selected() -> void:
	if _restoring:
		return
	var item: TreeItem = _objects.get_selected()
	if item != null:
		var index: int = int(str(item.get_metadata(0)))
		if index >= 0 and index < _items.size():
			records.select_record(_items[index])


func _render_tags() -> void:
	_tags.clear()
	var detail: Dictionary = records.detail
	_variant.text = "Show variant chain: " + " > ".join(_chain(detail))
	_variant.visible = not detail.is_empty()
	var table: RecordTable = RecordTable.build(detail, records.layer_order, _variant.button_pressed)
	_tags.columns = table.width()
	for i: int in table.width():
		_tags.set_column_title(i, table.titles[i])
		_tags.set_column_expand(i, true)
	var root: TreeItem = _tags.create_item()
	for row: Dictionary in table.rows:
		_add_row(root, row, table, true)


func _add_row(parent: TreeItem, row: Dictionary, table: RecordTable, top: bool) -> void:
	var item: TreeItem = _tags.create_item(parent)
	var cells: PackedStringArray = row["cells"]
	for i: int in cells.size():
		item.set_text(i, cells[i])
		item.set_tooltip_text(i, cells[i])
	var how: String = str(row.get("how", ""))
	if how == "dropped":
		for i: int in cells.size():
			item.set_custom_bg_color(i, Color(0.35, 0.08, 0.08))
	if HOW_COLORS.has(how):
		var color: Color = HOW_COLORS[how]
		item.set_custom_color(table.how_column(), color)
	var children: Array[Dictionary] = []
	var children_value: Variant = row.get("children")
	if children_value is Array:
		for child: Variant in children_value:
			if child is Dictionary:
				var child_row: Dictionary = child
				children.append(child_row)
	for child_row: Dictionary in children:
		_add_row(item, child_row, table, false)
	item.collapsed = top or not children.is_empty()


func _chain(detail: Dictionary) -> Array[String]:
	var chain: Array[String] = []
	var value: Variant = detail.get("variant_chain")
	if value is Array:
		var entries: Array = value
		for entry: Variant in entries:
			chain.append(str(entry))
	return chain


func focus_controls() -> Array[Control]:
	return [_object_search, _tag_search, _layer_filter, _same_tag, _dropped, _clear, _refresh, _cancel, _previous, _next, _objects, _variant, _tags]


func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if (key != null and key.pressed and not key.echo and key.keycode == KEY_F and key.is_command_or_control_pressed()
			and is_visible_in_tree() and _object_search.is_visible_in_tree()):
		_object_search.grab_focus()
		_object_search.select_all()
		get_viewport().set_input_as_handled()


func _search_key(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and key.keycode == KEY_ESCAPE:
		clear_filters()
		get_viewport().set_input_as_handled()


## Sends the current inputs to the model; a pending debounce is dropped.
func _apply_filters() -> void:
	_delay.stop()
	var layer: String = ""
	if _layer_filter.selected > 0:
		layer = _layer_filter.get_item_text(_layer_filter.selected)
	records.set_filters({"object": _object_search.text, "tag": _tag_search.text, "changed_by_layer": layer,
		"several_mods_same_tag": _same_tag.button_pressed, "dropped": _dropped.button_pressed})


func clear_filters() -> void:
	_reset_inputs()
	records.clear_filters()
	render()


func _reset_inputs() -> void:
	_delay.stop()
	_object_search.text = ""
	_tag_search.text = ""
	_layer_filter.selected = 0
	_same_tag.set_pressed_no_signal(false)
	_dropped.set_pressed_no_signal(false)


func _inputs_dirty() -> bool:
	return (not _object_search.text.is_empty() or not _tag_search.text.is_empty() or _layer_filter.selected > 0
			or _same_tag.button_pressed or _dropped.button_pressed)


## Keeps the "changed by layer" pick-list in step with the chain's layers (lowest priority first).
func _update_layers() -> void:
	if records.layer_order == _layer_items:
		return
	var wanted: String = str(records.filters.get("changed_by_layer", ""))
	_layer_items.assign(records.layer_order)
	_layer_filter.clear()
	_layer_filter.add_item("(any layer)")
	for key: String in _layer_items:
		_layer_filter.add_item(key)
		if key == wanted:
			_layer_filter.selected = _layer_filter.item_count - 1


func _matches_text() -> String:
	if records.pending or not records.available():
		return records.matches_text()
	if records.rows.is_empty() and records.total == 0 and records.unfiltered_total >= 0:
		if records.filters_active():
			return "No objects match the current filters. Use Clear filters to see all %d." % records.unfiltered_total
		return "This profile has no records."
	return records.matches_text()

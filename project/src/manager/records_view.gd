class_name RecordsView
extends VBoxContainer
## Displays only the rows and classification supplied by the service.

var manager: ManagerModel
var records: RecordsModel
var _started: bool = false
var _profile: String = ""
var _items: Array[Dictionary] = []

@onready var _status: Label = %RecordsStatus
@onready var _counts: Label = %RecordsCounts
@onready var _objects: Tree = %RecordObjects
@onready var _tags: Tree = %RecordTags
@onready var _previous: Button = %PreviousRecords
@onready var _next: Button = %NextRecords
@onready var _cancel: Button = %CancelRecords
@onready var _refresh: Button = %RefreshRecords
@onready var _variant: CheckBox = %RecordVariant


func bind(state: ManagerModel) -> void:
	manager = state
	records = RecordsModel.new(state.client)
	records.changed.connect(render)
	_refresh.pressed.connect(records.refresh)
	_variant.toggled.connect(func(_expanded: bool) -> void: _render_tags())
	_cancel.pressed.connect(records.cancel)
	_previous.pressed.connect(records.previous_page)
	_next.pressed.connect(records.next_page)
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
	_counts.text = "Classifications: " + JSON.stringify(records.counts)
	_cancel.disabled = not records.pending
	_previous.disabled = records.pending or records.page == 0
	_next.disabled = records.pending or records.next_cursor.is_empty()
	_refresh.disabled = records.pending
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
		item.set_text(3, str(data.get("layers", [])))
	_render_tags()


func _selected() -> void:
	var item: TreeItem = _objects.get_selected()
	if item != null:
		var index: int = int(str(item.get_metadata(0)))
		if index >= 0 and index < _items.size():
			records.select_record(_items[index])


func _render_tags() -> void:
	_tags.clear()
	var detail: Dictionary = records.detail
	_variant.text = "Show variant chain: " + str(detail.get("variant_chain", []))
	var tags: Array[Dictionary] = ManagerState.rows(detail.get("tags"))
	var columns: Array[String] = []
	for tag: Dictionary in tags:
		for authored: Dictionary in ManagerState.rows(tag.get("authored")):
			if not _visible_occurrence(authored, detail):
				continue
			var key: String = _occurrence(authored)
			if not columns.has(key):
				columns.append(key)
	_tags.columns = columns.size() + 4
	_tags.set_column_title(0, "Tag")
	_tags.set_column_title(1, "Vanilla (effective)")
	for i: int in columns.size():
		_tags.set_column_title(i + 2, columns[i])
	_tags.set_column_title(columns.size() + 2, "Effective")
	_tags.set_column_title(columns.size() + 3, "How")
	var root: TreeItem = _tags.create_item()
	for tag: Dictionary in tags:
		var row: TreeItem = _tags.create_item(root)
		row.set_text(0, str(tag.get("tag", "")))
		row.set_text(1, _effective_text(tag.get("vanilla")))
		for authored: Dictionary in ManagerState.rows(tag.get("authored")):
			if not _visible_occurrence(authored, detail):
				continue
			var column: int = columns.find(_occurrence(authored)) + 2
			var prefix: String = "> " if authored.get("winner", false) == true else ""
			row.set_text(column, prefix + _nodes_text(authored.get("values")))
			if authored.get("winner", false) == true:
				row.set_custom_font(column, _tags.get_theme_font("bold_font", "RichTextLabel"))
		row.set_text(columns.size() + 2, _effective_text(tag.get("effective")))
		var how: String = str(tag.get("how", ""))
		row.set_text(columns.size() + 3, how.to_upper())
		var colors: Dictionary = {"own": Color(0.5, 0.9, 0.5), "overridden": Color(1.0, 0.7, 0.4), "inherited": Color(0.6, 0.8, 1.0), "merged": Color(0.8, 0.7, 1.0), "added": Color(0.4, 1.0, 0.8), "dropped": Color(1.0, 0.4, 0.4)}
		if colors.has(how):
			var color: Color = colors[how]
			row.set_custom_color(columns.size() + 3, color)
		_add_children(row, tag, columns)
		row.collapsed = true


func _add_children(parent: TreeItem, tag: Dictionary, columns: Array[String]) -> void:
	for entry: Dictionary in ManagerState.rows(tag.get("vanilla")):
		_add_nodes(parent, ManagerState.rows(ManagerState.object(entry.get("node")).get("children")), 1)
	for entry: Dictionary in ManagerState.rows(tag.get("effective")):
		_add_nodes(parent, ManagerState.rows(ManagerState.object(entry.get("node")).get("children")), columns.size() + 2)
	for authored: Dictionary in ManagerState.rows(tag.get("authored")):
		if not _visible_occurrence(authored, records.detail):
			continue
		for node: Dictionary in ManagerState.rows(authored.get("values")):
			_add_nodes(parent, ManagerState.rows(node.get("children")), columns.find(_occurrence(authored)) + 2)


func _add_nodes(parent: TreeItem, nodes: Array[Dictionary], column: int) -> void:
	for node: Dictionary in nodes:
		var row: TreeItem = _tags.create_item(parent)
		row.set_text(0, str(node.get("name", "")))
		row.set_text(column, _node_text(node))
		_add_nodes(row, ManagerState.rows(node.get("children")), column)


func _visible_occurrence(authored: Dictionary, detail: Dictionary) -> bool:
	return _variant.button_pressed or str(authored.get("object_id", "")) == str(detail.get("id", ""))


static func _occurrence(authored: Dictionary) -> String:
	var source: Dictionary = ManagerState.object(authored.get("source"))
	return "%s / %s #%s/%s — %s:%s (%s)" % [str(source.get("layer_id", "")), str(authored.get("object_id", "")), str(authored.get("registry_order", 0)), str(authored.get("definition_order", 0)), str(source.get("logical_path", "")), str(source.get("line", 0)), str(source.get("source_id", ""))]


static func _node_text(node: Dictionary) -> String:
	var raw: String = str(node.get("raw_text", ""))
	var text: String = "(empty)" if raw.is_empty() else raw
	for attribute: Dictionary in ManagerState.rows(node.get("attributes")):
		text += " [%s=%s]" % [str(attribute.get("name", "")), str(attribute.get("value", ""))]
	return text


static func _nodes_text(value: Variant) -> String:
	var values: PackedStringArray = []
	for node: Dictionary in ManagerState.rows(value):
		values.append(_node_text(node))
	return "; ".join(values)


static func _effective_text(value: Variant) -> String:
	var values: PackedStringArray = []
	for entry: Dictionary in ManagerState.rows(value):
		values.append(_node_text(ManagerState.object(entry.get("node"))))
	return "; ".join(values)


func focus_controls() -> Array[Control]:
	return [_refresh, _cancel, _previous, _next, _objects, _variant, _tags]

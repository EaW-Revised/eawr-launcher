class_name WorkshopCollectionsView
extends Node
## Collection order is a draft, never an inferred dependency chain or install location.

var _model: ManagerModel
var _lookup: WorkshopLookup
var _dialog: ConfirmationDialog
var _url: LineEdit
var _name: LineEdit
var _preview: TextEdit
var _fetch: Button
var _menus: TopMenus
var _entries: Array[Dictionary] = []
var _waiting: bool = false


func bind(model: ManagerModel, screen: ManagerScreen, lookup: WorkshopLookup) -> void:
	_model = model
	_lookup = lookup
	_dialog = screen.get_node("%CollectionDialog") as ConfirmationDialog
	_url = screen.get_node("%CollectionURL") as LineEdit
	_name = screen.get_node("%CollectionName") as LineEdit
	_preview = screen.get_node("%CollectionPreview") as TextEdit
	_fetch = screen.get_node("%FetchCollection") as Button
	_menus = screen.menus
	_menus.chosen.connect(func(key: String) -> void:
		if key == TopMenus.IMPORT_COLLECTION:
			screen._guard(_open))
	_fetch.pressed.connect(_request)
	_url.text_changed.connect(func(_text: String) -> void:
		_entries.clear()
		_render())
	_name.text_changed.connect(func(_text: String) -> void: _render())
	_dialog.confirmed.connect(func() -> void:
		if not _waiting and _lookup.enabled and not _model.busy:
			WorkshopCollectionProfile.save(_model, _name.text, _entries))
	_lookup.collection_ready.connect(_received)
	_lookup.changed.connect(_render)
	_model.changed.connect(_render)
	_render()


func _open() -> void:
	_entries.clear()
	_name.text = "Workshop collection"
	_preview.text = "Paste a collection URL or id. Members keep the collection's order, the last one at the bottom (the strongest); unavailable members are kept as disabled draft rows."
	_dialog.popup_centered()
	_render()


func _render() -> void:
	_menus.set_disabled(TopMenus.IMPORT_COLLECTION, _model.busy or not _lookup.enabled or not _model.discovery_complete)
	_fetch.disabled = _model.busy or not _lookup.enabled or _waiting
	_url.editable = not _waiting
	_dialog.get_ok_button().disabled = _model.busy or not _lookup.enabled or _waiting or _entries.is_empty() or _name.text.strip_edges().is_empty()


func _request() -> void:
	_entries.clear()
	_waiting = true
	_preview.text = "Looking up collection..."
	if not _lookup.import_collection(_url.text):
		_waiting = false
		_preview.text = "Enable Steam lookups, enter a valid collection URL or id, and wait for any current lookup to finish."
	_render()


func _received(success: bool, children: Array[Dictionary]) -> void:
	if not _waiting:
		return
	_waiting = false
	_entries = draft_entries(children, _model.records) if success else ManagerState.rows([])
	var lines: PackedStringArray = []
	for entry: Dictionary in _entries:
		var key: String = str(entry["key"])
		lines.append("%d. %s — %s" % [lines.size() + 1, _model.layer_name(key),
			"not installed / unknown (disabled)" if entry.get("collection_missing", false) == true else "installed"])
	if lines.is_empty():
		_preview.text = "Collection is empty, private, unavailable, or could not be looked up. No profile was changed."
	else:
		_preview.text = "\n".join(lines) + "\n\nThe list is the load order: 1 is at the top (the weakest), the last one lands at the bottom (the strongest). This saves a draft. No items are downloaded. Play stays blocked while unavailable members remain; install in Steam and import again, or remove those rows. The service checks the saved order before Play."
	_render()


static func draft_entries(children: Array[Dictionary], records: Array[Dictionary]) -> Array[Dictionary]:
	var ordered: Array[Dictionary] = children.duplicate(true)
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(str(a.get("sortorder", 0))) < int(str(b.get("sortorder", 0))))
	var installed: Dictionary = {}
	for record: Dictionary in records:
		installed[str(record.get("key", ""))] = record
	var entries: Array[Dictionary] = []
	var seen: Dictionary = {}
	for child: Dictionary in ordered:
		var id: String = WorkshopLookup.collection_id(str(child.get("publishedfileid", "")))
		if id.is_empty() or seen.has(id):
			continue
		seen[id] = true
		var key: String = "workshop:" + id
		var record: Dictionary = ManagerState.object(installed.get(key))
		var available: bool = str(record.get("state", "")) in ["installed", "needs-update"] and not str(record.get("root", "")).is_empty()
		entries.append({"key": key, "root": str(record.get("root", "")) if available else "",
			"enabled": available, "unmanaged": not available, "collection_missing": not available})
	return entries

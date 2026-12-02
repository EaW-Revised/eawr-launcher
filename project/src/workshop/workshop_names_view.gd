class_name WorkshopNamesView
extends Node
## Presentation binding kept separate from the service's discovery and chain resolution.

var lookup: WorkshopLookup
var _model: ManagerModel
var _toggle: CheckBox
var _note: AcceptDialog
var _status: Label
var _refresh: Button
var _collections: WorkshopCollectionsView


func bind(model: ManagerModel, screen: ManagerScreen, transport: WorkshopTransport = null, settings_path: String = LayerNames.SETTINGS_PATH, cache_path: String = WorkshopLookup.CACHE_PATH) -> void:
	_model = model
	var adapter: WorkshopTransport = transport if transport != null else WorkshopTransport.new()
	add_child(adapter)
	lookup = WorkshopLookup.new(adapter, settings_path, cache_path)
	_toggle = screen.get_node("%SteamNames") as CheckBox
	_note = screen.get_node("%SteamNamesNote") as AcceptDialog
	_status = screen.get_node("%SteamNamesStatus") as Label
	_refresh = screen.get_node("%RefreshSteamNames") as Button
	_toggle.toggled.connect(func(value: bool) -> void: _save(value, true))
	_refresh.pressed.connect(func() -> void:
		lookup.lookup(_model.records, _model.names, true))
	_note.add_button("Turn off", false, "off")
	_note.confirmed.connect(func() -> void: _save(lookup.enabled, true))
	_note.canceled.connect(func() -> void: _save(lookup.enabled, true))
	_note.custom_action.connect(func(_action: String) -> void:
		if _save(false, true):
			_note.hide())
	_collections = WorkshopCollectionsView.new()
	add_child(_collections)
	_collections.bind(model, screen, lookup)
	lookup.changed.connect(_updated)
	model.changed.connect(_discover)
	_updated()
	if not lookup.noted:
		_note.popup_centered(Vector2i(560, 120))
		_note.get_ok_button().grab_focus()


func _save(value: bool, acknowledge: bool) -> bool:
	if lookup.set_enabled(value, acknowledge):
		return true
	_toggle.set_pressed_no_signal(lookup.enabled)
	_refresh.disabled = not lookup.enabled
	_status.text = "The Steam name setting could not be saved."
	return false


func _updated() -> void:
	_toggle.set_pressed_no_signal(lookup.enabled)
	_refresh.disabled = not lookup.enabled
	_status.text = "Names could not be looked up." if lookup.failed else ""
	_model.names.cached_titles = lookup.titles()
	_model.workshop_descriptions = lookup.descriptions()
	_model.workshop_updates.clear()
	for record: Dictionary in _model.records:
		if lookup.update_available(record):
			_model.workshop_updates[str(record.get("key", ""))] = true
	_model.changed.emit()


func _discover() -> void:
	if _model.discovery_complete:
		var updates: Dictionary = {}
		for record: Dictionary in _model.records:
			if lookup.update_available(record):
				updates[str(record.get("key", ""))] = true
		if updates != _model.workshop_updates:
			_model.workshop_updates = updates
			_model.changed.emit()
		lookup.lookup(_model.records, _model.names)

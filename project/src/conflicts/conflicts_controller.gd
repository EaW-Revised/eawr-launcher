class_name ConflictsController
extends RefCounted
## Puts the file view into the Conflicts tab and keeps it, the load order and the service source together
## (game#10289). Older services keep the previous table. Made once per manager screen, from the tab host.

const META: StringName = &"conflicts_controller"

var model: ManagerModel
var tabs: TabContainer
var order: LoadOrderEditor
var view: ConflictFilesView
var source: ServiceConflictSource
var _picked: String = ""


## The controller of this tab host, made on the first call.
static func of(tab_host: TabContainer, state: ManagerModel) -> ConflictsController:
	if tab_host.has_meta(META):
		return tab_host.get_meta(META)
	var made: ConflictsController = ConflictsController.new(tab_host, state)
	tab_host.set_meta(META, made)
	return made


func _init(tab_host: TabContainer, state: ManagerModel) -> void:
	tabs = tab_host
	model = state
	order = tabs.owner.get_node("%LoadOrder") as LoadOrderEditor
	source = ServiceConflictSource.new(model)
	model.conflicts = source
	view = ConflictFilesView.new()
	view.name = "ConflictFiles"
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.visible = false
	var page: ScrollContainer = (tabs.owner.get_node("%Conflicts") as Control).get_parent() as ScrollContainer
	page.add_child(view)
	view.bind(source)
	view.layer_picked.connect(func(key: String) -> void: _picked = key)
	source.changed.connect(_source_changed)
	order._tree.multi_selected.connect(func(_item: TreeItem, _column: int, on: bool) -> void:
		if on:
			follow_selection.call_deferred())


## Called with every manager render.
func render() -> void:
	var old: Control = tabs.owner.get_node("%Conflicts") as Control
	var page: ScrollContainer = old.get_parent() as ScrollContainer
	var usable: bool = source.available()
	old.visible = not usable
	view.visible = usable
	page.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if usable else ScrollContainer.SCROLL_MODE_AUTO
	page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED if usable else ScrollContainer.SCROLL_MODE_AUTO
	if usable:
		source.sync(order.dirty)


## A click on a list row: the list recolours, and the file view moves to that row if it has files.
func follow_selection() -> void:
	var current: TreeItem = order._tree.get_selected()
	if current == null:
		return
	OrderConflicts.apply(order)
	var key: String = OrderConflicts.key_of(order, current)
	if source.layers().has(key) and key != view.layer:
		_picked = key
		view.show_layer(key)


func _source_changed() -> void:
	view.note.text = source.note
	view.show_layer(_picked if not _picked.is_empty() else view.layer)
	view.note.text = source.note
	if source.ready:
		OrderConflicts.apply(order)
	else:
		order.render()

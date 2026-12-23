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
var actions: FileActions
var identical: IdenticalCheck
var counts: RowCounts
var cells: RowCountCells
## Below "Edit as patch"; both need a mods service that knows patch files (1.20).
var save_patch: Button = Button.new()
var show_features: Button = Button.new()
var _picked: String = ""
var _hooked: bool = false
## The last answer of an action, shown while the source has nothing to say.
var _said: String = ""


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
	# Before the view's own rebuild, so it builds the row the player is on.
	source.changed.connect(_source_changed)
	view.bind(source)
	view.run_check.pressed.connect(func() -> void:
		if source.failed():
			source.retry()
			source.sync(order.dirty)
		elif not model.busy and model.load_check.available() and not model.load_check.active:
			model.load_check.run())
	actions = FileActions.new()
	actions.name = "FileActions"
	tabs.owner.add_child(actions)
	var editor: LoadOrderEditor = order
	actions.setup(model, func() -> bool: return editor.dirty)
	actions.patch_done.connect(func(message: String, _mod_layer: Dictionary) -> void: _say(message))
	actions.reported.connect(_say)
	view.open_requested.connect(actions.open)
	view.play_requested.connect(actions.play)
	view.patch_requested.connect(actions.edit_as_patch)
	_add_patch_buttons()
	counts = RowCounts.new(actions.source)
	# A closure over the model alone: one over this controller, which holds the cells, would never be freed.
	var chosen: ManagerModel = model
	cells = RowCountCells.new(view, counts, func() -> String: return str(chosen.selected.get("id", "")))
	identical = IdenticalCheck.new(actions.source.read)
	identical.changed.connect(_compared)
	view.hide_identical.toggled.connect(func(_on: bool) -> void: _compare())
	view.selection_changed.connect(func() -> void:
		_sync_patch_buttons()
		_said = ""
		_progress())
	view.layer_picked.connect(func(key: String) -> void:
		_picked = key
		_said = ""
		_compare())
	order._tree.multi_selected.connect(func(_item: TreeItem, _column: int, on: bool) -> void:
		if on:
			follow_selection.call_deferred())
	order._tree.item_activated.connect(func() -> void: open_selected.call_deferred())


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
		_sync_run_button()
		_sync_patch_buttons()
	_hook_popout()


func _add_patch_buttons() -> void:
	save_patch.text = "Save as patch file…"
	save_patch.tooltip_text = "Turn the full copy of this file in your own mod into a small patch file with only your changes."
	show_features.text = "Submod features…"
	show_features.tooltip_text = "What the submods of this load order change with patch files, and whether it fits the installed mods."
	# A row of their own: beside "Edit as patch" they leave the note no width, and it then grows over the file list.
	var row: HFlowContainer = HFlowContainer.new()
	row.add_child(save_patch)
	row.add_child(show_features)
	view.add_child(row)
	actions.features.name_of = source.layer_name
	save_patch.pressed.connect(func() -> void:
		var files: Array[Dictionary] = view.selected_files()
		if actions.patch_file.fits(files, view.layer):
			actions.patch_file.start(str(files[0]["path"]), view.layer))
	show_features.pressed.connect(func() -> void: actions.features.open())
	_sync_patch_buttons()


func _sync_patch_buttons() -> void:
	var usable: bool = actions.patch_file.available()
	save_patch.visible = usable
	show_features.visible = usable
	save_patch.disabled = not usable or not actions.patch_file.fits(view.selected_files(), view.layer)


## A click on a list row: the list recolours, and the file view moves to that row if it has files.
func follow_selection() -> void:
	var current: TreeItem = order._tree.get_selected()
	if current == null:
		return
	OrderConflicts.apply(order)
	var key: String = OrderConflicts.key_of(order, current)
	if key.is_empty():
		return
	_picked = key # also before the index is there: it is shown when it arrives
	if source.layers().has(key) and key != view.layer:
		view.show_layer(key)
		_said = ""
		_compare()


## A double-click or Enter on a mod row in Advanced mode opens its files in the Conflicts tab (the mock-up's row action).
## A heading takes the same gesture to collapse or expand its group, so it is left alone.
func open_selected() -> void:
	var current: TreeItem = order._tree.get_selected()
	if current == null or not AdvancedMode.on(model) or OrderConflicts.key_of(order, current).is_empty():
		return
	var page: Control = (tabs.owner.get_node("%Conflicts") as Control).get_parent() as Control
	var index: int = tabs.get_tab_idx_from_control(page)
	if index >= 0 and not tabs.is_tab_hidden(index):
		follow_selection()
		tabs.current_tab = index


func _source_changed() -> void:
	if not source.ready:
		identical.forget()
		counts.forget()
	view.expect(_wanted())
	view.note.text = source.note if not source.note.is_empty() else _said
	_sync_run_button()
	_compare()
	order.render() # the list's own "run the load check" line follows the index
	if source.ready:
		OrderConflicts.apply(order)


func _sync_run_button() -> void:
	var failed: bool = source.failed()
	view.run_check.text = "Try again" if failed else "Run load check"
	view.run_check.visible = failed or (source.needs_check and not source.ready and not order.dirty and not model.load_check.active)
	view.run_check.disabled = not failed and (model.busy or not model.load_check.available())


## The row to show: the last one the player chose, else the one selected in the list, else what is shown.
func _wanted() -> String:
	var keys: Array[String] = source.layers()
	if keys.has(_picked):
		return _picked
	var current: TreeItem = order._tree.get_selected()
	var key: String = OrderConflicts.key_of(order, current) if current != null else ""
	return key if keys.has(key) else view.layer


func _say(message: String) -> void:
	_said = message
	view.note.text = message


## Only while "Hide identical copies" is ticked: the shown row's differing text copies.
func _compare() -> void:
	if not view.hide_identical.button_pressed or not source.ready or view.layer.is_empty():
		return
	var entries: Array[Dictionary] = []
	for section: String in ["wins", "loses", "dead"]:
		entries.append_array(source.entries(view.layer, section))
	identical.want(str(model.selected.get("id", "")), entries)
	_progress()


func _compared() -> void:
	TreePlace.rebuild_view(view)
	_sync_patch_buttons()
	_progress()


func _progress() -> void:
	var left: int = identical.pending()
	if left > 0:
		view.note.text = "Comparing %s more copies..." % CountText.grouped(left)
	else:
		view.note.text = source.note if not source.note.is_empty() else _said


## The compare window and the patch questions open where the player is: in the window that holds the tabs.
func _hook_popout() -> void:
	var split: VisibleSplit = tabs.owner.get_node_or_null("%ProfilesAndPlay") as VisibleSplit
	if _hooked or split == null or split.popout == null:
		return
	_hooked = true
	# The handler holds the split, not the pop-out whose signal it sits on (that would never be freed).
	split.popout.state_changed.connect(func() -> void:
		var popout: TabsPopOut = split.popout
		var target: Node = popout.window if popout.is_popped() else tabs.owner
		if target != null and actions.get_parent() != target and not actions.asking():
			actions.reparent(target, false))

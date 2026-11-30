class_name RecordsPopOut
extends RefCounted
## Moves the Records pane between its tab and a window of its own (size and position are remembered).

const KEY: String = "window:records"

var view: Control
var settings: LayerNames
var window: Window
## Where the window node lives; the scene root when null (tests pass their own node).
var window_parent: Node
## True while the view is being moved between tab and window (tab bookkeeping must not run then).
var moving: bool = false
signal state_changed()
var _home: Node
var _index: int = 0


func _init(records_view: Control, store: LayerNames) -> void:
	view = records_view
	settings = store


func is_popped() -> bool:
	return window != null


func toggle() -> void:
	if is_popped():
		dock()
	else:
		pop_out()


func pop_out() -> void:
	if is_popped() or view.get_parent() == null:
		return
	_home = view.get_parent()
	_index = view.get_index()
	window = Window.new()
	window.title = "Records"
	window.min_size = Vector2i(560, 360)
	window.wrap_controls = false
	window.close_requested.connect(dock)
	(window_parent if window_parent != null else _home.get_tree().root).add_child(window)
	moving = true
	view.reparent(window, false)
	moving = false
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_set_tab_hidden(true)
	WindowMemory.restore(window, settings, KEY, Vector2i(1000, 640))
	window.size_changed.connect(func() -> void:
		if window != null:
			WindowMemory.save(window, settings, KEY))
	window.show()
	state_changed.emit()


func dock() -> void:
	if not is_popped():
		return
	WindowMemory.save(window, settings, KEY)
	var host: Node = _home
	moving = true
	view.reparent(host, false)
	moving = false
	host.move_child(view, mini(_index, host.get_child_count() - 1))
	window.queue_free()
	window = null
	_set_tab_hidden(false)
	state_changed.emit()
	# Home is the tab's scroll page (or the tab container itself in older layouts and tests).
	var page: Node = view if host is TabContainer else host
	if page.get_parent() is TabContainer:
		(page.get_parent() as TabContainer).current_tab = page.get_index()


## While the view is in its window its (now empty) scroll page tab is hidden.
func _set_tab_hidden(hidden: bool) -> void:
	if _home != null and not (_home is TabContainer) and _home.get_parent() is TabContainer:
		(_home.get_parent() as TabContainer).set_tab_hidden(_home.get_index(), hidden)

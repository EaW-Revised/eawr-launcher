class_name RecordsPopOut
extends RefCounted
## Moves the Records pane between its tab and a window of its own (size and position are remembered).

const KEY: String = "window:records"

var view: Control
var settings: LayerNames
var window: Window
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
	window.size_changed.connect(func() -> void: WindowMemory.save(window, settings, KEY))
	_home.get_tree().root.add_child(window)
	view.reparent(window, false)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	WindowMemory.restore(window, settings, KEY, Vector2i(1000, 640))
	window.show()


func dock() -> void:
	if not is_popped():
		return
	WindowMemory.save(window, settings, KEY)
	var host: Node = _home
	view.reparent(host, false)
	host.move_child(view, mini(_index, host.get_child_count() - 1))
	window.queue_free()
	window = null
	if host is TabContainer:
		(host as TabContainer).current_tab = view.get_index()

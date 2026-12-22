class_name TabsPopOut
extends RefCounted
## Moves the whole right-hand tab area between its place beside the load order and a window of its own, with one
## button at the end of the tab bar. The tabs keep their state; the window's size and position are remembered. The
## window is a child of the manager screen, so the controls inside it stay the screen's own (`%Name` lookups work).

const KEY: String = "window:details"

signal state_changed()

var tabs: TabContainer
var settings: LayerNames
var window: Window
## Where the window node lives; the tabs' owner (the manager screen) when null.
var window_parent: Node
var button: Button = Button.new()
var _home: Node
var _index: int = 0


func _init(tab_area: TabContainer, store: LayerNames) -> void:
	tabs = tab_area
	settings = store
	button.name = "PopOutTabs"
	button.text = "Pop out"
	button.tooltip_text = "Move all these tabs into their own window"
	button.pressed.connect(toggle)
	var bar: TabBar = tabs.get_tab_bar()
	bar.add_child(button)
	button.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT, Control.PRESET_MODE_MINSIZE)
	button.grow_horizontal = Control.GROW_DIRECTION_BEGIN


func is_popped() -> bool:
	return window != null


func toggle() -> void:
	if is_popped():
		dock()
	else:
		pop_out()


func pop_out() -> void:
	var host: Node = window_parent if window_parent != null else tabs.owner
	if is_popped() or tabs.get_parent() == null or host == null:
		return
	_home = tabs.get_parent()
	_index = tabs.get_index()
	window = Window.new()
	window.title = "Mod details - Revised Launcher"
	window.min_size = Vector2i(560, 360)
	window.wrap_controls = false
	# The project embeds subwindows (dialogs); this one has to be able to go to another monitor.
	window.visible = false # force_native cannot change on a shown window
	window.force_native = DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS)
	window.close_requested.connect(dock)
	host.add_child(window)
	tabs.reparent(window, false)
	tabs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	WindowMemory.restore(window, settings, KEY, Vector2i(1000, 700), true)
	window.size_changed.connect(func() -> void:
		if window != null:
			WindowMemory.save(window, settings, KEY))
	window.show()
	if window.force_native:
		StartPlaceGuard.watch(window, Rect2i(window.position, window.size), false)
	button.text = "Dock back"
	state_changed.emit()


func dock() -> void:
	if not is_popped():
		return
	WindowMemory.save(window, settings, KEY)
	tabs.reparent(_home, false)
	_home.move_child(tabs, mini(_index, _home.get_child_count() - 1))
	window.queue_free()
	window = null
	button.text = "Pop out"
	state_changed.emit()

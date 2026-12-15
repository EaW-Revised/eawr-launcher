class_name DimOverlay
extends ColorRect
## The dimming behind modal dialogs and the Add-from-Steam picker (mock-up v7 ".shade": black at #000a over the
## whole window). One overlay per window: it is shown while any watched dialog is open, so every dialog and the
## picker share it and none draws its own.

const SCENE_PATH: String = "res://scenes/dim_overlay.tscn"
const SHADE: Color = Color("000000aa")

var _watched: Array[Window] = []


## Adds the overlay to `host` (a full-window control) and starts watching every dialog under it, now and later.
static func install(host: Control) -> DimOverlay:
	var scene: PackedScene = load(SCENE_PATH)
	var overlay: DimOverlay = scene.instantiate() as DimOverlay
	host.add_child(overlay)
	for node: Node in host.find_children("*", "Window", true, false):
		if dims(node):
			overlay.watch(node as Window)
	host.get_tree().node_added.connect(overlay._on_node_added)
	return overlay


## Dims the window while `window` is open. Watching the same window twice is harmless. A window that leaves the tree
## and comes back (the tab area moving into the pop-out window and back takes its dialogs along) is watched again
## without a second connection: the signals are still there from the first time.
func watch(window: Window) -> void:
	if window == null or _watched.has(window):
		return
	_watched.append(window)
	if not window.visibility_changed.is_connected(refresh):
		window.visibility_changed.connect(refresh)
	var forget: Callable = _forget.bind(window)
	if not window.tree_exiting.is_connected(forget):
		window.tree_exiting.connect(forget)
	refresh()


func _forget(window: Window) -> void:
	_watched.erase(window)
	refresh()


func refresh() -> void:
	var open: bool = false
	for window: Window in _watched:
		open = open or (is_instance_valid(window) and window.visible)
	visible = open


## Modal dialogs and the picker dim the window; menus and other popups do not.
static func dims(node: Node) -> bool:
	return node is AcceptDialog or node is FirstRunPicker


func _on_node_added(node: Node) -> void:
	if dims(node) and is_inside_tree() and get_parent().is_ancestor_of(node):
		watch(node as Window)

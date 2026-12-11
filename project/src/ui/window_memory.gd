class_name WindowMemory
extends RefCounted
## Saves and restores the rectangle of a pop-out Window in the launcher settings. Positions are screen positions.

## Room kept above a window for its title bar.
const TITLE: int = 32


## The saved place if it still shows on a screen, otherwise beside the main window or centred.
static func restore(window: Window, store: LayerNames, key: String, fallback: Vector2i) -> void:
	var root: Window = window.get_tree().root
	var saved: Variant = store.ui_value(key) if store != null else null
	if not saved is Dictionary:
		saved = {"x": root.position.x + 40, "y": root.position.y + 40, "w": fallback.x, "h": fallback.y}
	var rect: Dictionary = saved
	var size: Vector2i = Vector2i(clampi(int(str(rect.get("w", fallback.x))), 400, 8000),
		clampi(int(str(rect.get("h", fallback.y))), 300, 8000))
	var screens: Array[Rect2i] = []
	for index: int in DisplayServer.get_screen_count():
		var usable: Rect2i = DisplayServer.screen_get_usable_rect(index)
		if usable.size.y > TITLE:
			screens.append(usable.grow_side(SIDE_TOP, -TITLE))
	var position: Vector2i = Vector2i(int(str(rect.get("x", 40))), int(str(rect.get("y", 40))))
	if not screens.is_empty():
		var plan: Dictionary = MainWindowGeometry.plan(saved, 1.0, screens, root.current_screen, -1, {}, window.min_size)
		size = plan["size"]
		position = plan["position"]
	window.size = size
	window.position = position


static func save(window: Window, store: LayerNames, key: String) -> void:
	if store != null:
		store.set_ui_value(key, {"x": window.position.x, "y": window.position.y, "w": window.size.x, "h": window.size.y})

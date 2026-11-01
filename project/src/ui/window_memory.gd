class_name WindowMemory
extends RefCounted
## Saves and restores the rectangle of a pop-out Window in the launcher settings.


static func restore(window: Window, store: LayerNames, key: String, fallback: Vector2i) -> void:
	window.size = fallback
	var saved: Variant = store.ui_value(key) if store != null else null
	if saved is Dictionary:
		var rect: Dictionary = saved
		var width: int = clampi(int(str(rect.get("w", fallback.x))), 400, 8000)
		var height: int = clampi(int(str(rect.get("h", fallback.y))), 300, 8000)
		window.size = Vector2i(width, height)
		window.position = Vector2i(int(str(rect.get("x", 40))), int(str(rect.get("y", 40))))


static func save(window: Window, store: LayerNames, key: String) -> void:
	if store != null:
		store.set_ui_value(key, {"x": window.position.x, "y": window.position.y, "w": window.size.x, "h": window.size.y})

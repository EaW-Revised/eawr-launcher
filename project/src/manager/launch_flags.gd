class_name LaunchFlags
extends RefCounted
## The launch object a profile saves, and the optional "Fog of war: off" flag inside it.


## The profile's launch settings. no_fog is written only when on, so other profiles stay unchanged.
static func build(mode: String, render_thread: String, fps: Variant, no_fog: bool) -> Dictionary:
	var launch: Dictionary = {"mode": mode, "render_thread": render_thread, "frame_rate_limit": fps}
	if no_fog:
		launch["no_fog"] = true
	return launch


## True only for a real boolean true (a string or a number never turns a flag on).
static func enabled(values: Dictionary, key: String) -> bool:
	return typeof(values.get(key)) == TYPE_BOOL and values[key]

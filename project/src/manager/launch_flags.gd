class_name LaunchFlags
extends RefCounted
## The launch object a profile saves, and the optional "Fog of war: off" flag inside it.


## The profile's launch settings. no_fog is written only when on, so other profiles stay unchanged.
## Mode and Render thread are gone (owner 2026-11-30: outdated): the launcher never sends them, and the service fills its
## own defaults (front-end, Separate: the only render thread the game runs).
static func build(fps: Variant, no_fog: bool, skip_intros: bool = false) -> Dictionary:
	var launch: Dictionary = {"frame_rate_limit": fps}
	if no_fog:
		launch["no_fog"] = true
	if skip_intros:
		launch["skip_intros"] = true
	return launch


## The launch keys the launcher no longer writes. Old values in a profile are ignored (no migration).
const RETIRED: Array[String] = ["mode", "render_thread"]


## A profile for profile.save without the retired launch keys (the service fills its own defaults).
static func without_retired(profile: Dictionary) -> Dictionary:
	var trimmed: Dictionary = ManagerModel.object(profile.get("launch")).duplicate()
	var found: bool = false
	for key: String in RETIRED:
		found = trimmed.erase(key) or found
	if not found:
		return profile
	var copy: Dictionary = profile.duplicate()
	copy["launch"] = trimmed
	return copy


## The params of an outgoing request: a profile.save loses the retired launch keys (a copy; the caller's profile is kept).
static func outgoing(method: String, params: Dictionary) -> Dictionary:
	if method != "profile.save" or not (params.get("profile") is Dictionary):
		return params
	return params.merged({"profile": without_retired(ManagerState.object(params.get("profile")))}, true)


## True only for a real boolean true (a string or a number never turns a flag on).
static func enabled(values: Dictionary, key: String) -> bool:
	return typeof(values.get(key)) == TYPE_BOOL and values[key]

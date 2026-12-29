class_name LaunchFlags
extends RefCounted
## The launch object and opt-in flags saved per profile.


## The profile's launch settings. Optional flags are written only when on.
## Mode and Render thread are gone (owner 2026-11-30: outdated): the launcher never sends them, and the service fills its
## own defaults (front-end, Separate: the only render thread the game runs).
static func build(fps: Variant, no_fog: bool, skip_intros: bool = false, render_driver: String = "", game_files: String = "") -> Dictionary:
	var launch: Dictionary = {"frame_rate_limit": fps}
	if render_driver == D3D12:
		launch["render_driver"] = D3D12
	if no_fog:
		launch["no_fog"] = true
	if skip_intros:
		launch["skip_intros"] = true
	if not game_files.is_empty():
		launch["game_data"] = game_files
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


## The rendering engine a profile asks for: the value of launch.render_driver. Absent = the game's default (Vulkan).
const D3D12: String = "d3d12"


## "d3d12" only when the profile says exactly that and `os_name` is Windows (macOS and Linux have no Direct3D 12);
## anything else (absent, unknown, other platform) is "" = the game's default.
static func render_driver(values: Dictionary, os_name: String = OS.get_name()) -> String:
	return D3D12 if os_name == "Windows" and values.get("render_driver") == D3D12 else ""


## Which of the game's own files a profile plays with: the values of launch.game_data. Absent = as installed.
const INSTALLED: String = "installed"
const SHARED: String = "shared"
const STEAM_PATCH: String = "steam-patch"


static func game_data(values: Dictionary) -> String:
	var stored: Variant = values.get("game_data")
	return str(stored) if stored in [SHARED, STEAM_PATCH] else INSTALLED


## True only for a real boolean true (a string or a number never turns a flag on).
static func enabled(values: Dictionary, key: String) -> bool:
	return typeof(values.get(key)) == TYPE_BOOL and values[key]


static func direct_arguments(launch: Dictionary, project_path: String, game_root: String) -> PackedStringArray:
	# No --render-thread: the game project's own thread model (Separate, the only one it runs) applies.
	var arguments: PackedStringArray = ["--path", project_path]
	if render_driver(launch) == D3D12:
		arguments.append_array(["--rendering-driver", D3D12])  # an engine argument: before "--", never after it
	arguments.append_array(["--", "--eawr-front-end", "--eawr-game-root", game_root])
	if enabled(launch, "no_fog"):
		arguments.append("--eawr-no-fog")  # "Fog of war: off": single player only, the game refuses it in multiplayer
	if enabled(launch, "skip_intros"):
		arguments.append("--eawr-skip-intros")
	if game_data(launch) == SHARED:
		arguments.append("--eawr-shared-files")
	return arguments

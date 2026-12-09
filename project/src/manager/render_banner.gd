class_name RenderBanner
extends RefCounted
## What the game's last start ran on, read from the engine banner in the game's own godot.log.
##
## Godot prints one line when the renderer starts: "Vulkan 1.3.260 - Forward+ - Using Device #0: NVIDIA - NVIDIA GeForce
## RTX 4070" or "D3D12 12_0 - Forward+ - Using Device #0: ...". The manager reads that line only; it never writes the log.

const LOG: String = "logs/godot.log"
## The banner is one of the first lines; a bigger log is not read further.
const MAX_BYTES: int = 262144
const API_NAMES: Dictionary = {"Vulkan": "Vulkan", "D3D12": "Direct3D 12"}


## {"api": "Direct3D 12", "driver": "D3D12", "level": "12_0", "device": "NVIDIA GeForce RTX 4070"} for the first
## banner line in `text`, or an empty Dictionary when there is none (a start that failed before it, another renderer).
static func parse(text: String) -> Dictionary:
	var pattern: RegEx = RegEx.new()
	pattern.compile("(?m)^(Vulkan|D3D12) (\\S+) - Forward\\+ - Using Device #\\d+: (.+?) - (.+?)\\s*$")
	var found: RegExMatch = pattern.search(text)
	if found == null:
		return {}
	var driver: String = found.get_string(1)
	return {"api": str(API_NAMES.get(driver, driver)), "driver": driver, "level": found.get_string(2), "device": found.get_string(4)}


## The line under the dropdown. `asked` is the profile's launch.render_driver ("" = default, "d3d12").
## Plain words; when the game did not run on what the profile asks for, it says so.
static func line(info: Dictionary, asked: String) -> String:
	if info.is_empty():
		return "Last start: no renderer line in the game log yet."
	var text: String = "Last start: %s %s on %s." % [info["api"], info["level"], info["device"]]
	if asked == LaunchFlags.D3D12 and info["driver"] != "D3D12":
		text += " This profile asks for Direct3D 12; that start used %s." % info["api"]
	return text


## The banner of the game's last start in `folder` (the game's user-data folder; empty = its own default).
static func read(folder: String = "") -> Dictionary:
	var path: String = (folder if not folder.is_empty() else GameWindowPlace.game_folder()).path_join(LOG)
	if not FileAccess.file_exists(path):
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var bytes: PackedByteArray = file.get_buffer(mini(MAX_BYTES, int(file.get_length())))
	return parse(bytes.get_string_from_utf8())

class_name RenderRow
extends RefCounted
## The "Rendering engine" row of a profile's Launch tab: a dropdown (Default (Vulkan) / Direct3D 12). Windows only:
## Vulkan is the one API elsewhere, so the row is hidden there. What the last start ran on stays in the game's
## log and in About's Copy details.

var _row: Control = null
var _driver: OptionButton = null


func _init(row: Control, driver: OptionButton) -> void:
	_row = row
	_driver = driver


## The saved launch.render_driver of the selected profile into the dropdown ("" = Default). A stored value this PC
## cannot use stays on the profile: the row is hidden there and `value()` still reports it.
func select(launch: Dictionary) -> void:
	_driver.select(1 if str(launch.get("render_driver", "")) == LaunchFlags.D3D12 else 0)


## What Save launch settings writes: "d3d12" or "" (Default).
func value() -> String:
	return LaunchFlags.D3D12 if _driver.selected == 1 else ""


func show_for(_profile: Dictionary, locked: bool) -> void:
	_driver.disabled = locked
	_row.visible = OS.get_name() == "Windows"

class_name RenderRow
extends RefCounted
## The "Rendering engine" row of a profile's Launch tab: a dropdown (Default (Vulkan) / Direct3D 12) and, under it, the
## API the game's last start ran on. Windows only: Vulkan is the one API elsewhere, so the row is hidden there.

var _row: Control = null
var _driver: OptionButton = null
var _last: Label = null
## "<log modified time>|<requested driver>" of the line now shown: the log is read again only when it changes.
var _key: String = ""


func _init(row: Control, driver: OptionButton, last: Label) -> void:
	_row = row
	_driver = driver
	_last = last


## The saved launch.render_driver of the selected profile into the dropdown ("" = Default). A stored value this PC
## cannot use stays on the profile: the row is hidden there and `value()` still reports it.
func select(launch: Dictionary) -> void:
	_driver.select(1 if str(launch.get("render_driver", "")) == LaunchFlags.D3D12 else 0)


## What Save launch settings writes: "d3d12" or "" (Default).
func value() -> String:
	return LaunchFlags.D3D12 if _driver.selected == 1 else ""


func show_for(profile: Dictionary, locked: bool) -> void:
	_driver.disabled = locked
	_row.visible = OS.get_name() == "Windows"
	_last.visible = _row.visible
	if not _row.visible:
		return
	var log_path: String = GameWindowPlace.game_folder().path_join(RenderBanner.LOG)
	var asked: String = LaunchFlags.render_driver(ManagerModel.object(profile.get("launch")))
	var key: String = "%d|%s" % [FileAccess.get_modified_time(log_path), asked]
	if key == _key:
		return
	_key = key
	_last.text = RenderBanner.line(RenderBanner.read(), asked)

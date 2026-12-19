class_name GameFilesRow
extends RefCounted
## The "Game files" row of a profile's Launch tab: which of the game's own files the profile plays with, and what that
## means for the selected mods. Hidden with a service that does not know the setting.

const EDITIONS: Dictionary[String, String] = {"steam": "Steam", "gog": "GOG", "disc": "2007 disc"}
const CHOICES: Array[String] = [LaunchFlags.INSTALLED, LaunchFlags.SHARED, LaunchFlags.STEAM_PATCH]

var model: GameFilesModel
var _manager: ManagerModel
var _row: Control
var _choice: OptionButton
var _note: Label
var _show: Button
var _list: AcceptDialog
var _steam: Button
var _steam_folder: SteamPatchFolder
var _steam_dialog: FileDialog


func _init(screen: Control, manager: ManagerModel) -> void:
	_manager = manager
	model = GameFilesModel.new(manager.client)
	_row = screen.get_node("%GameFilesRow") as Control
	_choice = screen.get_node("%GameFiles") as OptionButton
	_note = screen.get_node("%GameFilesNote") as Label
	_show = screen.get_node("%GameFilesShow") as Button
	_list = screen.get_node("%GameFilesDialog") as AcceptDialog
	model.changed.connect(_render_note)
	_choice.item_selected.connect(func(_index: int) -> void: _render_note())
	_show.pressed.connect(_open_list)
	_steam = screen.get_node("%GameFilesSteam") as Button
	_steam_folder = SteamPatchFolder.new(manager)
	_steam_folder.accepted.connect(_steam_found)
	_steam_dialog = FileDialog.new()
	_steam_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_steam_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_steam_dialog.use_native_dialog = true
	_steam_dialog.title = "Choose the folder of the Steam version"
	_steam_dialog.dir_selected.connect(_steam_folder.choose)
	screen.add_child(_steam_dialog)
	_steam.pressed.connect(func() -> void: _steam_dialog.popup_centered_ratio(0.75))


## "found (Steam)" for the header line; an older service only knows its own word for the install.
static func found_text(game: Dictionary) -> String:
	if not game.has("edition"):
		return "found (%s)" % str(game.get("kind", "other"))
	var edition: String = EDITIONS.get(str(game["edition"]), "")
	var parts: PackedStringArray = PackedStringArray() if edition.is_empty() else PackedStringArray([edition])
	if game.get("patched") == false:
		parts.append("older game files")
	return "found" if parts.is_empty() else "found (%s)" % ", ".join(parts)


func select(launch: Dictionary) -> void:
	_choice.select(maxi(CHOICES.find(LaunchFlags.game_data(launch)), 0))


## What Save launch settings writes. Empty with a service that does not know the setting: nothing is sent then.
func value() -> String:
	return CHOICES[_choice.selected] if model.available() and _choice.selected >= 0 else ""


func show_for(profile: Dictionary, locked: bool) -> void:
	model.sync(profile, _manager.busy or _manager.game_root().is_empty())
	_row.visible = model.available()
	_choice.disabled = locked
	# The saved choice stays selectable, so that a profile from another computer shows what it asks for.
	_choice.set_item_disabled(1, not _patched() and _choice.selected != 1)
	_choice.set_item_disabled(2, not _steam_patch_usable() and _choice.selected != 2)
	_choice.set_item_tooltip(1, "" if _patched() else "This game already plays with these files.")
	_choice.set_item_tooltip(2, "" if _steam_patch_usable() else ("This game already has the patch." if _patched()
		else "Needs the Steam version on this computer. Use \"Choose Steam folder...\" when it was not found."))
	_steam.visible = _row.visible and not _patched() and not _steam_patch_usable() and _steam_folder.available()
	_steam.disabled = locked
	_render_note()


## The player asked for the patch by naming the folder: it is chosen, and saved with the launch settings as ever.
func _steam_found() -> void:
	_choice.set_item_disabled(2, false)
	_choice.select(2)
	_render_note()


func _patched() -> bool:
	return _manager.game.get("patched") == true


func _steam_patch_usable() -> bool:
	return not _patched() and _manager.game.get("steam_patch") == true


func _render_note() -> void:
	var text: String = note_text()
	_note.text = text
	_note.visible = _row.visible and not text.is_empty()
	_show.visible = _note.visible and _choice.selected == 1 and not model.list_text().is_empty()


func note_text() -> String:
	match CHOICES[maxi(_choice.selected, 0)]:
		LaunchFlags.SHARED:
			return _shared_text()
		LaunchFlags.STEAM_PATCH:
			return "" if _steam_patch_usable() else "No Steam version with the patch was found on this computer. The game does not start with this choice until you choose its folder."
	return "" if _patched() else "Steam players can join when they choose \"Play with disc and GOG players\"."


func _shared_text() -> String:
	if model.pending:
		return "Checking which maps are older..."
	if not model.known():
		return "The game plays with the files that the disc and GOG versions also have."
	var parts: PackedStringArray = PackedStringArray()
	for kind: Array in [["skirmish_maps", "skirmish map", "skirmish maps"], ["planet_maps", "planet map", "planet maps"]]:
		var amount: int = model.count(str(kind[0]))
		if amount > 0:
			parts.append("%d %s" % [amount, str(kind[1 if amount == 1 else 2])])
	return "With these mods no map is an older version." if parts.is_empty() \
		else "Older versions in use with these mods: %s." % ", ".join(parts)


func _open_list() -> void:
	(_list.get_node("Files") as TextEdit).text = model.list_text()
	_list.popup_centered()

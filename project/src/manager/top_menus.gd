class_name TopMenus
extends RefCounted
## The Profile and Workshop menus of the top bar. Every entry has a string key; `chosen` fires with the key when
## the player picks an enabled entry, and `trigger` does the same for tests and scripts. Disabled entries never fire.

signal chosen(key: String)

const NEW_PROFILE: String = "new-profile"
const NEW_COPY: String = "new-copy"
const RENAME: String = "rename"
const DELETE: String = "delete"
const IMPORT_LIST: String = "import-list"
const EXPORT_LIST: String = "export-list"
const IMPORT_COLLECTION: String = "import-collection"
const BROWSE_WORKSHOP: String = "browse-workshop"
const STEAM_MODS: String = "steam-mods"
const STEAM_GAME: String = "steam-game"
## Hook for "Add a mod from a zip": the entry exists but is disabled until the zip import is wired to it.
## To enable it: set_disabled(ADD_ZIP, false) and connect to `chosen` for this key.
const ADD_ZIP: String = "add-zip"

var _items: Dictionary = {}


static func set_popup_pressed(popup: PopupMenu, pressed: bool) -> void:
	if pressed:
		var box: StyleBoxFlat = popup.get_theme_stylebox("hover").duplicate() as StyleBoxFlat
		box.bg_color = Color("444444")
		popup.add_theme_stylebox_override("hover", box)
	else:
		popup.remove_theme_stylebox_override("hover")


func bind(profile_menu: MenuButton, workshop_menu: MenuButton) -> void:
	var image: Image = Image.new()
	image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><path d="M4 5l4 4 4-4" fill="none" stroke="#eee" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>')
	var chevron: ImageTexture = ImageTexture.create_from_image(image)
	profile_menu.icon = chevron
	workshop_menu.icon = chevron
	_fill(profile_menu, [
		[NEW_PROFILE, "New profile…", ""],
		[NEW_COPY, "New copy…", ""],
		[RENAME, "Rename…", ""],
		[],
		[IMPORT_LIST, "Import mod list…", ""],
		[EXPORT_LIST, "Export mod list…", ""],
		[],
		[DELETE, "Delete…", ""]])
	_fill(workshop_menu, [
		[IMPORT_COLLECTION, "Import Workshop collection…", ""],
		[BROWSE_WORKSHOP, "Browse EaW Workshop", "Open Steam. Use Refresh after downloads finish."],
		[],
		[STEAM_MODS, "Get Workshop mods from Steam…", "With Valve's SteamCMD, also without the Steam program."],
		[STEAM_GAME, "Get game files from Steam…", "With Valve's SteamCMD, for accounts that own the game."],
		[],
		[ADD_ZIP, "Add from zip…", "Not available yet."]])
	set_disabled(ADD_ZIP, true)


func trigger(key: String) -> void:
	if _items.has(key) and not is_disabled(key):
		chosen.emit(key)


func has(key: String) -> bool:
	return _items.has(key)


func is_disabled(key: String) -> bool:
	if not _items.has(key):
		return true
	var item: Dictionary = _items[key]
	var popup: PopupMenu = item["popup"]
	var index: int = item["index"]
	return popup.is_item_disabled(index)


func set_disabled(key: String, value: bool) -> void:
	if not _items.has(key):
		return
	var item: Dictionary = _items[key]
	var popup: PopupMenu = item["popup"]
	var index: int = item["index"]
	popup.set_item_disabled(index, value)


func set_tooltip(key: String, text: String) -> void:
	if not _items.has(key):
		return
	var item: Dictionary = _items[key]
	var popup: PopupMenu = item["popup"]
	var index: int = item["index"]
	popup.set_item_tooltip(index, text)


func _fill(button: MenuButton, entries: Array) -> void:
	var popup: PopupMenu = button.get_popup()
	# Window size includes the theme's 8 px shadow on each side.
	popup.min_size.x = 246
	popup.visibility_changed.connect(func() -> void:
		if popup.visible:
			popup.size.x = maxi(popup.size.x, 246))
	popup.window_input.connect(func(event: InputEvent) -> void:
		var mouse: InputEventMouseButton = event as InputEventMouseButton
		if mouse != null and mouse.button_index == MOUSE_BUTTON_LEFT:
			set_popup_pressed(popup, mouse.pressed))
	popup.popup_hide.connect(func() -> void: set_popup_pressed(popup, false))
	popup.clear()
	for entry: Array in entries:
		if entry.is_empty():
			popup.add_separator()
			continue
		var key: String = str(entry[0])
		popup.add_item(str(entry[1]))
		var index: int = popup.item_count - 1
		popup.set_item_metadata(index, key)
		popup.set_item_tooltip(index, str(entry[2]))
		_items[key] = {"popup": popup, "index": index}
	popup.index_pressed.connect(func(index: int) -> void:
		trigger(str(popup.get_item_metadata(index))))

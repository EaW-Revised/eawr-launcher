class_name ZipImportController
extends Node
## "Add from zip" (Workshop menu entry TopMenus.ADD_ZIP): the file dialog, the name-clash prompt (Cancel / Keep both / Replace) and the result line
## with "Add to this profile". `request()` is the entry point the Workshop menu calls. There is no undo anywhere.

var model: ManagerModel
var order: LoadOrderEditor
var shell_open: Callable = OS.shell_open
var menus: TopMenus
var result_line: HBoxContainer
var result_label: Label
var add_button: Button
var folder_button: Button
var file_dialog: FileDialog
var clash_dialog: ConfirmationDialog
var _plan: Dictionary = {}
var _zip_path: String = ""
var _added: Dictionary = {}
var _in_order: bool = false


## Adds the result line and the dialogs to the manager screen and wires the Workshop menu entry.
static func attach(screen: ManagerScreen, state: ManagerModel) -> ZipImportController:
	var controller: ZipImportController = ZipImportController.new()
	controller.name = "ZipImport"
	screen.add_child(controller)
	controller.setup(screen, state)
	return controller


func setup(screen: ManagerScreen, state: ManagerModel) -> void:
	model = state
	order = screen.get_node("%LoadOrder") as LoadOrderEditor
	var bar: Control = screen.get_node("TopBar") as Control
	menus = screen.menus
	menus.chosen.connect(func(key: String) -> void:
		if key == TopMenus.ADD_ZIP:
			request())
	result_line = HBoxContainer.new()
	result_line.name = "ZipResult"
	result_line.visible = false
	result_label = Label.new()
	result_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_line.add_child(result_label)
	add_button = Button.new()
	add_button.text = "Add to this profile"
	add_button.pressed.connect(add_to_profile)
	result_line.add_child(add_button)
	folder_button = Button.new()
	folder_button.text = "Show folder"
	folder_button.pressed.connect(func() -> void: shell_open.call(str(_added.get("path", ""))))
	result_line.add_child(folder_button)
	screen.add_child(result_line)
	screen.move_child(result_line, bar.get_index() + 1)
	file_dialog = FileDialog.new()
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	file_dialog.filters = PackedStringArray(["*.zip ; Zip archives"])
	file_dialog.title = "Pick a zip that holds a mod"
	file_dialog.file_selected.connect(open_zip)
	add_child(file_dialog)
	clash_dialog = ConfirmationDialog.new()
	clash_dialog.title = "A mod with this name already exists"
	clash_dialog.ok_button_text = "Replace"
	clash_dialog.get_ok_button().add_theme_color_override("font_color", Color(1.0, 0.55, 0.55))
	clash_dialog.cancel_button_text = "Cancel"
	clash_dialog.add_button("Keep both", false, ZipModImport.KEEP_BOTH)
	clash_dialog.custom_action.connect(_clash_action)
	clash_dialog.confirmed.connect(func() -> void: _install(ZipModImport.REPLACE))
	add_child(clash_dialog)
	model.changed.connect(sync)
	sync()


func sync() -> void:
	var reason: String = unavailable_reason()
	menus.set_disabled(TopMenus.ADD_ZIP, not reason.is_empty())
	menus.set_tooltip(TopMenus.ADD_ZIP, reason if not reason.is_empty() else "Pick a .zip with a mod. It is unpacked into the game's Mods folder.")
	add_button.disabled = model.selected.is_empty() or model.busy or _in_order


## Why Add from zip cannot be used right now, or "".
func unavailable_reason() -> String:
	if model.game_root().is_empty():
		return "The game was not found, so there is no Mods folder to add to."
	if model.busy:
		return "Wait for the launcher to finish its current work."
	return ""


func request() -> void:
	if unavailable_reason().is_empty() and DisplayServer.get_name() != "headless":
		file_dialog.popup_centered_ratio(0.7)


## Checks the zip; asks about a name clash; otherwise unpacks straight away.
func open_zip(path: String) -> void:
	result_line.visible = false
	_zip_path = path
	_plan = ZipModCheck.check(path)
	if not UpdateData.flag(_plan["ok"]):
		_fail(str(_plan["error"]))
		return
	var dir: String = ZipModImport.mods_dir(model.game_root())
	var existing: String = ZipModImport.clash(dir, str(_plan["name"]))
	if existing.is_empty():
		_install("")
		return
	clash_dialog.dialog_text = "\"%s\" is already in the game's Mods folder.\nReplacing it deletes the old copy and puts the new one in its place. This cannot be reversed." % existing
	clash_dialog.popup_centered()


func _clash_action(action: StringName) -> void:
	clash_dialog.hide()
	_install(str(action))


func _install(mode: String) -> void:
	var dir: String = ZipModImport.mods_dir(model.game_root())
	var done: Dictionary = ZipModImport.install(_plan, _zip_path, dir, mode)
	if not UpdateData.flag(done["ok"]):
		_fail(str(done["error"]))
		return
	_added = {"path": str(done["path"]), "name": str(done["name"]), "title": str(_plan["title"])}
	var shown: String = str(done["path"]).replace("/", "\\")
	result_label.text = "✓ Added \"%s\" to the game's Mods folder: %s" % [str(_plan["title"]), shown]
	result_label.tooltip_text = result_label.text
	add_button.text = "Add to this profile"
	_in_order = false
	sync()
	result_line.visible = true
	model.banner = ""
	if not model.busy and not order.dirty:
		model.refresh()
	else:
		model.changed.emit()


func _fail(message: String) -> void:
	model.show_error("✕ \"%s\": %s" % [_zip_path.get_file(), message])


## Puts the added mod at the end of the order being edited. The player still saves the order.
func add_to_profile() -> void:
	if _added.is_empty() or model.selected.is_empty():
		return
	var key: String = "mods:" + str(_added["name"])
	var record: Dictionary = {"key": key, "root": str(_added["path"])}
	for known: Dictionary in model.records:
		if str(known.get("key", "")).to_lower() == key.to_lower():
			record = known
			break
	order.add_layer(record)
	_in_order = true
	add_button.disabled = true
	add_button.text = "Added - save the order"

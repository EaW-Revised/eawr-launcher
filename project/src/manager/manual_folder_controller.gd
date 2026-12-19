class_name ManualFolderController
extends Node
## "Add folder…" in the Add popup (issue 26): pick a local mod folder, check it, keep its path in the launcher
## settings (ManualFolders) and rediscover, so the service lists it with source Manual; then it is added to the order
## being edited, as Add layer would. "Forget" drops a stored folder from the settings (the mod's files are not touched).

const INVALID_TIP: String = "'%s' has no drive letter (or is otherwise not a full folder path), so the launcher leaves it out of discovery. Choose it and press Forget folder, then add the folder again with the Add folder… button."

var model: ManagerModel
var screen: ManagerScreen
var order: LoadOrderEditor
var add_button: Button
var choice: OptionButton
var forget_button: Button
var folder_dialog: FileDialog
## Test seam: called with no arguments instead of showing the folder dialog (tests then call folder_picked).
var pick_folder: Callable = Callable()
## The folder waiting for the refreshed discovery to list it, and whether that refresh has started.
var pending: String = ""
var _refresh_started: bool = false
## True while the Save / Discard question this controller raised is open (a cancel then rediscovers in the background).
var _asked: bool = false
var _listed: PackedStringArray = PackedStringArray([":unset"]) # never a stored list, so the first sync fills


static func attach(owner_screen: ManagerScreen, state: ManagerModel) -> ManualFolderController:
	var controller: ManualFolderController = ManualFolderController.new()
	controller.name = "ManualFolders"
	owner_screen.add_child(controller)
	controller.setup(owner_screen, state)
	return controller


func setup(owner_screen: ManagerScreen, state: ManagerModel) -> void:
	screen = owner_screen
	model = state
	order = screen.get_node("%LoadOrder") as LoadOrderEditor
	add_button = screen.get_node("%AddFolder") as Button
	choice = screen.get_node("%ManualFolderChoice") as OptionButton
	forget_button = screen.get_node("%ForgetFolder") as Button
	folder_dialog = FileDialog.new()
	folder_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	folder_dialog.access = FileDialog.ACCESS_FILESYSTEM
	folder_dialog.use_native_dialog = true
	folder_dialog.title = "Pick a mod folder, or a folder with Workshop mods"
	folder_dialog.dir_selected.connect(folder_picked)
	add_child(folder_dialog)
	add_button.pressed.connect(request)
	forget_button.pressed.connect(forget_selected)
	choice.item_selected.connect(func(_index: int) -> void: sync())
	(screen.get_node("%UnsavedOrderDialog") as ConfirmationDialog).canceled.connect(_cancelled)
	model.changed.connect(_model_changed)
	model.workshop_watch.refresh_dropped.connect(_drop_pending)
	sync()


## Opens the folder picker (the Add popup closes first, as the native dialog takes the focus).
func request() -> void:
	(screen.get_node("%AddPopup") as PopupPanel).hide()
	if pick_folder.is_valid():
		pick_folder.call()
		return
	folder_dialog.popup_centered_ratio(0.6)


## The picked folder: refused with a reason in the banner, or stored and rediscovered.
func folder_picked(path: String) -> void:
	var message: String = ManualFolders.problem(path)
	if message.is_empty():
		var listed: Dictionary = ManualFolders.record_for(model.records, path)
		if not listed.is_empty() and str(listed.get("kind", "")) != "manual":
			message = "'%s' is already listed as %s (%s): use Add mod." % [ManualFolders.normalize(path),
				model.names.display(str(listed.get("key", "")), str(listed.get("name", ""))), DetailsBlock.source(str(listed.get("key", "")), listed)]
	if not message.is_empty():
		model.show_problem("✕ Add folder: " + message)
		return
	var library: String = ManualFolders.workshop_library(path)
	if not ManualFolders.add(model.names, path if library.is_empty() else library):
		model.show_problem("✕ Add folder: the folder could not be saved in the launcher settings.")
		return
	pending = ManualFolders.normalize(path)
	if not library.is_empty() and not pending.get_base_dir().to_lower().ends_with("/" + ManualFolders.WORKSHOP_CONTENT):
		pending = "" # the whole folder: its mods are listed, none joins the order
	_refresh_started = false
	sync()
	_rediscover()


## Forgets the folder chosen in the list and rediscovers without it. Profiles that use it keep their layer.
func forget_selected() -> void:
	var folder: String = selected_folder()
	if folder.is_empty():
		return
	if not ManualFolders.forget(model.names, folder):
		model.show_problem("✕ Forget folder: the launcher settings could not be saved.")
		return
	sync()
	_rediscover()


func selected_folder() -> String:
	if choice.selected < 0 or choice.selected >= choice.item_count or choice.is_item_disabled(choice.selected):
		return ""
	return str(choice.get_item_metadata(choice.selected))


func sync() -> void:
	var folders: PackedStringArray = ManualFolders.stored(model.names) + ManualFolders.invalid(model.names)
	if folders != _listed:
		_fill(folders)
	choice.disabled = folders.is_empty() or model.busy
	choice.tooltip_text = selected_folder() if not selected_folder().is_empty() else "Folders added with Add folder… (source Manual)."
	add_button.disabled = model.busy
	forget_button.disabled = model.busy or selected_folder().is_empty()


## Rebuilt only when the stored list changed, so an open drop-down is not reset by unrelated model updates.
func _fill(folders: PackedStringArray) -> void:
	var keep: String = selected_folder()
	_listed = folders
	choice.clear()
	for folder: String in folders:
		var usable: bool = ManualFolders.full_path(folder)
		var label: String = folder.get_file() if usable and not folder.get_file().is_empty() else folder
		if usable and ManualFolders.workshop_library(folder) == folder:
			label += " (Workshop mods)"
		choice.add_item(label if usable else "⚠ %s: not a full folder path" % label)
		choice.set_item_metadata(choice.item_count - 1, folder)
		choice.set_item_tooltip(choice.item_count - 1, folder if usable else INVALID_TIP % folder)
		if ManualFolders.same(folder, keep):
			choice.select(choice.item_count - 1)
	if folders.is_empty():
		choice.add_item("No added folders")
		choice.set_item_disabled(0, true)
	if choice.selected < 0 and choice.item_count > 0:
		choice.select(0)


func _rediscover() -> void:
	if model.busy:
		return # discovery is already running or the model is busy; Refresh picks the folder up later.
	_asked = order.dirty
	screen.guard(model.refresh)


## Save / Discard cancelled after Add or Forget: the stored list already changed, so discovery runs in the background
## (as for a Steam change), keeping the order being edited; a picked folder still joins that order once it is listed.
func _cancelled() -> void:
	if not _asked:
		return
	_asked = false
	_refresh_started = true
	if not model.workshop_watch.rediscover():
		_drop_pending()


## Also when a background refresh is dropped: the folder stays stored and the next Refresh lists it, so no message
## about the old records (issue 134).
func _drop_pending() -> void:
	if not _refresh_started:
		return
	pending = ""
	_refresh_started = false


func _model_changed() -> void:
	sync()
	_asked = _asked and model.discovery_complete # the guarded refresh ran: its question is answered
	if pending.is_empty():
		return
	if not model.discovery_complete:
		_refresh_started = true
		return
	if not _refresh_started or model.busy or model.workshop_watch.rediscovering():
		return
	var record: Dictionary = ManualFolders.record_for(model.records, pending)
	var folder: String = pending
	_drop_pending()
	if record.is_empty():
		model.show_problem("✕ Add folder: the EAWR service did not list '%s'." % folder)
	elif not model.selected.is_empty() and not order.is_locked():
		order.add_layer(record)

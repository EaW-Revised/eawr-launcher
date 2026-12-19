class_name ZipImportController
extends Node
signal availability_changed
## "Add from zip" (Workshop menu entry TopMenus.ADD_ZIP): the file dialog, the name-clash prompt (Cancel / Keep both / Replace) and the result line
## `request()` is shared by the Workshop menu and first-run card. There is no undo anywhere.

var model: ManagerModel
var order: LoadOrderEditor
var shell_open: Callable = OS.shell_open
var menus: TopMenus
var bar_button: Button
## The green result bar (v7 z2) under the found line; `result_row` holds its text, path link and Show folder.
var result_line: PanelContainer
var result_row: HBoxContainer
var result_label: Label
var path_link: LinkButton
var folder_button: Button
var file_dialog: FileDialog
var clash_dialog: ConfirmationDialog
var clash_body: Label
var keep_both_button: Button
var replace_button: Button
var progress_line: HBoxContainer
var progress_label: Label
var cancel_button: Button
var _thread: Thread
var _job: ZipImportJob
var _mode: String = ""
## Test seam: make the next unpack cancel itself after this many bytes (-1 = never).
var cancel_after_bytes: int = -1
var _plan: Dictionary = {}
var _zip_path: String = ""
var _added: Dictionary = {}
## An unpacked mod that joins the order once the service has searched the Mods folder again.
var _unlisted: Dictionary = {}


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
	bar_button = screen.get_node("%AddZip") as Button
	bar_button.pressed.connect(request)
	menus.chosen.connect(func(key: String) -> void:
		if key == TopMenus.ADD_ZIP:
			request())
	result_line = PanelContainer.new()
	result_line.name = "ZipResult"
	result_line.visible = false
	result_line.add_theme_stylebox_override("panel", NoticeStyle.box(NoticeStyle.OK))
	result_row = HBoxContainer.new()
	result_line.add_child(result_row)
	result_label = Label.new()
	result_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	result_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	result_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	result_label.mouse_filter = Control.MOUSE_FILTER_PASS  # the full path is its tooltip, which a Label ignoring the mouse never shows
	result_row.add_child(result_label)
	path_link = LinkButton.new()
	style_link(path_link)
	path_link.pressed.connect(func() -> void: shell_open.call(str(_added.get("path", ""))))
	result_row.add_child(path_link)
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result_row.add_child(spacer)
	folder_button = Button.new()
	folder_button.text = "Show folder"
	folder_button.pressed.connect(func() -> void: shell_open.call(str(_added.get("path", ""))))
	result_row.add_child(folder_button)
	screen.add_child(result_line)
	screen.move_child(result_line, (screen.get_node("Installed") as Control).get_index() + 1)
	progress_line = HBoxContainer.new()
	progress_line.name = "ZipProgress"
	progress_line.visible = false
	progress_label = Label.new()
	progress_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	progress_line.add_child(progress_label)
	cancel_button = Button.new()
	cancel_button.text = "Cancel"
	cancel_button.pressed.connect(cancel)
	progress_line.add_child(cancel_button)
	screen.add_child(progress_line)
	screen.move_child(progress_line, bar.get_index() + 1)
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
	clash_dialog.borderless = true
	var content: VBoxContainer = VBoxContainer.new()
	content.custom_minimum_size = Vector2(490, 0)
	var heading: Label = Label.new()
	heading.text = "A mod with this name already exists"
	heading.add_theme_font_override("font", heading.get_theme_font("bold_font", "RichTextLabel"))
	heading.add_theme_font_size_override("font_size", 18)
	content.add_child(heading)
	clash_body = Label.new()
	clash_body.custom_minimum_size = Vector2(490, 0)
	clash_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(clash_body)
	clash_dialog.add_child(content)
	# Enter and Escape both mean Cancel: the OK button (which Enter presses) is hidden, and Replace, which destroys the old
	# copy, is only ever a deliberate click on its own red button.
	clash_dialog.get_ok_button().hide()
	clash_dialog.cancel_button_text = "Cancel"
	# Order as in mock-up v7 and the owner's answer: Cancel / Keep both / Replace (the right-hand buttons sit after Cancel).
	keep_both_button = clash_dialog.add_button("Keep both", true, ZipModImport.KEEP_BOTH)
	replace_button = clash_dialog.add_button("Replace", true, ZipModImport.REPLACE)
	ReplaceStyle.apply(replace_button)
	DialogButtons.group_right(clash_dialog)
	clash_dialog.custom_action.connect(_clash_action)
	add_child(clash_dialog)
	model.changed.connect(sync)
	model.changed.connect(_model_changed)
	sync()


func sync() -> void:
	var reason: String = unavailable_reason()
	var tooltip: String = reason if not reason.is_empty() else "Pick a .zip with a mod. It is unpacked into the game's Mods folder."
	menus.set_disabled(TopMenus.ADD_ZIP, not reason.is_empty())
	menus.set_tooltip(TopMenus.ADD_ZIP, tooltip)
	bar_button.disabled = (model.first_run and model.guide_step <= 1) or not reason.is_empty()
	bar_button.tooltip_text = tooltip
	availability_changed.emit()


## Zip path link: lighter blue on hover, darker on press, both from the strip's blue (the default theme barely tells them apart).
static func style_link(link: LinkButton) -> void:
	link.add_theme_color_override("font_color", StripStyle.BLUE.lightened(0.5))
	link.add_theme_color_override("font_hover_color", StripStyle.BLUE.lightened(0.8))
	link.add_theme_color_override("font_hover_pressed_color", StripStyle.BLUE.lightened(0.2))
	link.add_theme_color_override("font_pressed_color", StripStyle.BLUE.lightened(0.2))
	link.add_theme_color_override("font_focus_color", StripStyle.BLUE.lightened(0.5))
	link.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.45))


## A very long mod title must not widen the window: keep head and tail, the full text goes in the tooltip.
static func shorten(text: String, limit: int = 48) -> String:
	if text.length() <= limit:
		return text
	var head: int = (limit - 1) / 2
	return text.substr(0, head) + "…" + text.substr(text.length() - (limit - 1 - head))


## Why Add from zip cannot be used right now, or "".
func unavailable_reason() -> String:
	if model.game_root().is_empty():
		return "The game was not found, so there is no Mods folder to add to."
	if is_running() or not _unlisted.is_empty():
		return "A zip is being unpacked. Wait for it, or cancel it."
	if model.busy:
		return "Wait for the launcher to finish its current work."
	if not model.selected.is_empty() and model.selected_locked():
		return "Close the running instance before changing this profile."
	return ""


## True while a zip is being unpacked on the worker thread.
func is_running() -> bool:
	return _thread != null


func request() -> void:
	if unavailable_reason().is_empty() and DisplayServer.get_name() != "headless":
		file_dialog.popup_centered_ratio(0.7)


## Checks the zip; asks about a name clash; otherwise unpacks straight away.
func open_zip(path: String) -> void:
	if is_running():
		return
	result_line.visible = false
	_zip_path = path
	_plan = ZipModCheck.check(path)
	if not UpdateData.flag(_plan["ok"]):
		_fail(str(_plan["error"]))
		return
	var dir: String = model.mods_dir()
	var existing: String = ZipModImport.clash(dir, str(_plan["name"]))
	if existing.is_empty():
		_install("")
		return
	clash_body.text = "“%s” is already in the game's Mods folder.\nReplacing it deletes the old copy and puts the new one in its place. The old copy is gone for good." % existing
	keep_both_button.text = "Keep both (%s)" % ZipModImport.free_name(dir, str(_plan["name"]))
	clash_dialog.popup_centered(Vector2i(550, 200))
	DialogCentre.keep_centred(clash_dialog)
	clash_dialog.get_cancel_button().grab_focus()


func _clash_action(action: StringName) -> void:
	clash_dialog.hide()
	_install(str(action))


## Unpacks on a worker thread (the window stays alive), with a progress line and a Cancel button.
func _install(mode: String) -> void:
	if is_running():
		return
	_mode = mode
	_job = ZipImportJob.new()
	_job.cancel_after_bytes = cancel_after_bytes
	_thread = Thread.new()
	progress_label.text = "Unpacking \"%s\"…" % shorten(str(_plan["title"]))
	progress_line.visible = true
	cancel_button.disabled = false
	sync()
	var dir: String = model.mods_dir()
	if _thread.start(ZipModImport.run.bind(_plan, _zip_path, dir, mode, _job)) != OK:
		_thread = null
		progress_line.visible = false
		sync()
		_fail("The zip could not be unpacked (no worker thread).")
		return
	set_process(true)


## Stops the unpacking at the next step. The staging folder is removed and the Mods folder is left as it was.
func cancel() -> void:
	if is_running():
		_job.cancel()
		cancel_button.disabled = true
		progress_label.text = "Cancelling…"


func _process(_delta: float) -> void:
	poll()


## Shows progress, and finishes the add once the worker thread is done.
func poll() -> void:
	if not is_running():
		set_process(false)
		return
	if not _job.is_finished():
		if not _job.is_cancelled():
			var state: Dictionary = _job.progress()
			var total: int = maxi(UpdateData.integer(state["total"]), 1)
			progress_label.text = "Unpacking \"%s\": %d%% (%d of %d MB)" % [shorten(str(_plan["title"])), 100 * UpdateData.integer(state["done"]) / total,
				UpdateData.integer(state["done"]) / 1048576, UpdateData.integer(state["total"]) / 1048576]
		return
	_thread.wait_to_finish()
	_thread = null
	progress_line.visible = false
	_complete(_job.result())


## Blocks until the unpack is over (tests, and closing the launcher).
func wait_for_finish() -> void:
	while is_running():
		poll()
		OS.delay_msec(2)


func _exit_tree() -> void:
	if is_running():
		_job.cancel()
		_thread.wait_to_finish()
		_thread = null


func _complete(done: Dictionary) -> void:
	if not UpdateData.flag(done["ok"]):
		sync()
		_fail(str(done["error"]))
		return
	# The service refuses an order with a mod it has not seen, and the welcome screen saves as soon as the mod joins.
	if _mode != ZipModImport.REPLACE and not model.selected.is_empty() and model.workshop_watch.rediscover(true):
		_unlisted = done
		return
	_show_added(done)


## Once the search for the unpacked mod is over, also when it found nothing: the folder is there.
func _model_changed() -> void:
	if _unlisted.is_empty() or model.busy or model.workshop_watch.rediscovering():
		return
	var done: Dictionary = _unlisted
	_unlisted = {}
	_show_added(done, true)


## `searched`: the service has just searched the folders and lists the new mod.
func _show_added(done: Dictionary, searched: bool = false) -> void:
	_added = {"path": str(done["path"]), "name": str(done["name"]), "title": str(_plan["title"])}
	# Discovery normally supplies this row, but an unsaved order must not be
	# refreshed away. Keep the just-installed folder visible until the next discovery.
	var key: String = "mods:" + str(done["name"])
	var known: bool = false
	for record: Dictionary in model.records:
		if str(record.get("key", "")).to_lower() == key.to_lower():
			known = true
	if not known:
		model.records.append({"key": key, "root": str(done["path"]), "name": str(_plan["title"]), "kind": "mods-folder", "state": "installed"})
	var windows: bool = OS.get_name() == "Windows"
	var full_path: String = str(done["path"]).replace("/", "\\") if windows else str(done["path"])
	var slash: String = String.chr(92) if windows else "/"
	var shown: String = slash.join(["…", str(done["path"]).get_base_dir().get_base_dir().get_file(), "Mods", shorten(str(done["name"]))])
	var title: String = str(_plan["title"])
	result_label.text = "✓ Added “%s” to the game's Mods folder:" % shorten(title)
	path_link.text = shown
	path_link.tooltip_text = full_path
	result_label.tooltip_text = full_path if shorten(title) == title else title + "
" + full_path
	if _mode != ZipModImport.REPLACE and not model.selected.is_empty():
		_add_to_profile()
		var found: bool = false
		for layer: Dictionary in ManagerModel.rows(order.draft.get("layers")):
			if str(layer.get("key", "")).to_lower() == ("mods:" + str(done["name"])).to_lower() and layer.get("enabled", true) == true and layer.get("unmanaged", false) != true:
				found = true
		if not found:
			result_label.text += " — Could not add to the current profile; add it after the profile is unlocked."
	sync()
	result_line.visible = true
	model.banner = ""
	if not model.busy and not order.dirty:
		model.refresh()
	else:
		# The service keeps the catalog of its last scan, and the order check, the profile status and the load check all
		# read it: without a rescan it still calls the new folder "not installed" (issue 216). The background rediscover
		# keeps the profile and the order being edited. When it cannot start now (the launcher is busy), the next
		# mods.changes poll sees the new folder and runs it. Not again after the search that came before the mod joined.
		if not searched:
			model.workshop_watch.rediscover()
		model.changed.emit()


func _fail(message: String) -> void:
	model.show_problem("✕ “%s”: %s" % [_zip_path.get_file(), message])


## Puts the added mod at the bottom of the order being edited (the strongest place). The player still saves the order.
func _add_to_profile() -> void:
	if _added.is_empty() or model.selected.is_empty():
		return
	var key: String = "mods:" + str(_added["name"])
	var layers: Array[Dictionary] = ManagerModel.rows(order.draft.get("layers"))
	for layer: Dictionary in layers:
		if str(layer.get("key", "")).to_lower() == key.to_lower():
			if not order.is_locked():
				layer["enabled"] = true
				layer["root"] = str(_added["path"])
				order.draft["layers"] = layers
				order._edit()
			return
	var record: Dictionary = {"key": key, "root": str(_added["path"])}
	for known: Dictionary in model.records:
		if str(known.get("key", "")).to_lower() == key.to_lower():
			record = known
			break
	order.add_layer(record)

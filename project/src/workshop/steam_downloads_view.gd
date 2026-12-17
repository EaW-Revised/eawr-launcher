class_name SteamDownloadsView
extends Node
## "Get game files from Steam" and "Get Workshop mods from Steam" in the Workshop menu: what to fetch and where to. The login
## itself happens in SteamCMD's own window; this dialog knows the account name only.

const ACCOUNT_KEY: String = "steam_account"
const FOLDER_KEY: String = "steam_files_folder"
const AGREEMENT: String = "https://store.steampowered.com/subscriber_agreement/"
const ABOUT: String = "Start opens SteamCMD, Valve's own download program, in its own window. Type your password and Steam Guard code there; the launcher never sees them. The downloads then run by themselves. Steam's rules apply, and the account must own Empire at War.\nThe launcher stores only your account name. SteamCMD keeps a saved login in %s, so the next time needs no password. Anyone who can read your files could use it."
const NO_LIST: String = "No list of subscribed mods was found: it comes from the Steam program on this computer. Copy the file %s from a computer with Steam (folder steamapps/workshop) and choose it here, or put your mods in a Workshop collection and paste its link."

var setup: SteamCmdSetup = SteamCmdSetup.new()
var run: SteamCmdRun = SteamCmdRun.new()
var dialog: AcceptDialog = AcceptDialog.new()
var account: LineEdit = LineEdit.new()
var game: CheckBox = CheckBox.new()
var items: TextEdit = TextEdit.new()
var folder: LineEdit = LineEdit.new()
var status: Label = Label.new()
var start: Button
var cancel: Button
var sign_out: Button
var subscribed: Button
var list_file: Button
var missing: Button
var collection: Button
var use_game: Button
var add_mods: Button
var new_profile: Button
var _status_box: ScrollContainer = ScrollContainer.new()
var _model: ManagerModel
var _screen: ManagerScreen
var _lookup: WorkshopLookup
var _arrived: PackedStringArray = PackedStringArray()
var _game_arrived: bool = false
var _waiting_collection: bool = false
var _profile_waiting: bool = false
var _refresh_started: bool = false


func bind(model: ManagerModel, screen: ManagerScreen, lookup: WorkshopLookup) -> void:
	_model = model
	_screen = screen
	_lookup = lookup
	add_child(setup)
	add_child(run)
	_build()
	screen.add_child(dialog)
	screen.menus.chosen.connect(func(key: String) -> void:
		if key == TopMenus.STEAM_GAME or key == TopMenus.STEAM_MODS:
			open(key == TopMenus.STEAM_GAME))
	setup.finished.connect(_set_up)
	run.changed.connect(_progress)
	run.finished.connect(_finished)
	_lookup.collection_ready.connect(_collection)
	_model.changed.connect(_model_changed)
	tree_exiting.connect(setup.cancel)
	_render()


func open(with_game: bool) -> void:
	if not _busy():
		account.text = _setting(ACCOUNT_KEY, "")
		folder.text = _setting(FOLDER_KEY, SteamCmdPlaces.default_files_dir())
		game.button_pressed = with_game
		_arrived.clear()
		_game_arrived = false
		status.text = ""
		if not with_game and items.text.is_empty():
			add_ids(_without_present(SteamItemList.subscribed(subscription_file())))
	_render()
	dialog.popup_centered()


## Steam's own list beside the library the game or an installed mod lies in, or "".
func subscription_file() -> String:
	var places: PackedStringArray = PackedStringArray([_model.game_root()])
	for record: Dictionary in _model.records:
		places.append(str(record.get("root", "")))
	for place: String in places:
		var clean: String = place.replace("\\", "/")
		var at: int = clean.to_lower().rfind("/steamapps/")
		var path: String = clean.left(at).path_join("steamapps/workshop").path_join(SteamItemList.FILE_NAME)
		if at > 0 and FileAccess.file_exists(path):
			return path
	return ""


func add_ids(ids: PackedStringArray) -> int:
	var listed: PackedStringArray = SteamItemList.from_text(items.text)
	var added: int = 0
	for id: String in ids:
		if not listed.has(id):
			listed.append(id)
			added += 1
	if added > 0:
		items.text = "\n".join(listed) + "\n"
	_render()
	return added


## Workshop mods the selected profile names and this computer lacks, each after the mods it is known to need.
func missing_ids() -> PackedStringArray:
	var chains: ChainParents = ChainParents.shipped()
	var ids: PackedStringArray = PackedStringArray()
	for layer: Dictionary in ManagerState.rows(_model.selected.get("layers")):
		var key: String = str(layer.get("key", ""))
		var wanted: Array[String] = chains.ancestors_of(key)
		wanted.append(key)
		for needed: String in wanted:
			var id: String = LayerNames.workshop_id(needed)
			if not id.is_empty() and not ids.has(id):
				ids.append(id)
	return _without_present(ids)


func _without_present(ids: PackedStringArray) -> PackedStringArray:
	var missing_here: PackedStringArray = ids.duplicate()
	for record: Dictionary in _model.records:
		if not str(record.get("root", "")).is_empty() and str(record.get("state", "")) != "missing":
			missing_here.erase(LayerNames.workshop_id(str(record.get("key", ""))))
	return missing_here


func press_start() -> void:
	var ids: PackedStringArray = SteamItemList.from_text(items.text)
	var problem: String = SteamCmdRun.folder_problem(folder.text)
	if not SteamCmdRun.account_ok(account.text.strip_edges()):
		problem = "Enter your Steam account name, the one you log in with."
	elif not game.button_pressed and ids.is_empty():
		problem = "Choose the game files, or add at least one mod."
	if problem.is_empty() and not (_model.names.set_setting(ACCOUNT_KEY, account.text.strip_edges()) and _model.names.set_setting(FOLDER_KEY, folder.text)):
		problem = "The launcher settings could not be saved."
	status.text = problem
	_arrived.clear()
	_game_arrived = false
	if problem.is_empty():
		if SteamCmdPlaces.installed():
			_start_run()
		else:
			status.text = "Getting SteamCMD from Valve…"
			setup.install()
	_render()


func press_sign_out() -> void:
	status.text = "Signing out…"
	_render.call_deferred()
	var deleted: bool = await setup.sign_out(_setting(ACCOUNT_KEY, ""))
	deleted = _model.names.set_setting(ACCOUNT_KEY, "") and deleted
	account.text = ""
	status.text = "Signed out. SteamCMD, its saved login and the account name were deleted. Downloaded files stay." if deleted \
		else "The login data could not be deleted completely. Delete this folder by hand: " + SteamCmdPlaces.root()
	_render()


func _set_up(problem: String) -> void:
	status.text = problem
	if problem.is_empty() and SteamCmdPlaces.installed():
		_start_run()
	_render()


func _start_run() -> void:
	status.text = run.start(account.text.strip_edges(), folder.text.replace("\\", "/"), game.button_pressed, SteamItemList.from_text(items.text))
	if status.text.is_empty():
		_progress()


func _progress() -> void:
	if run.running:
		status.text = "Log in to Steam in the SteamCMD window. Finished: %d of %d." % [run.done_count(), SteamItemList.from_text(items.text).size() + int(game.button_pressed)]
	_render()


func _finished(problem: String, result: SteamCmdLog) -> void:
	var lines: PackedStringArray = PackedStringArray()
	if not problem.is_empty():
		lines.append(problem)
	_game_arrived = result.game_known and result.game == SteamCmdLog.Reason.NONE
	if result.game_known:
		lines.append("Game files: " + ("arrived." if _game_arrived else SteamCmdLog.WORDS[result.game] + "."))
	_arrived.clear()
	for id: String in result.items:
		if result.items[id] == SteamCmdLog.Reason.NONE:
			_arrived.append(id)
		else:
			lines.append("%s: %s." % [_model.layer_name("workshop:" + id), SteamCmdLog.WORDS[result.items[id]]])
	if not _arrived.is_empty():
		lines.append("%d of %d mods arrived." % [_arrived.size(), SteamItemList.from_text(items.text).size()])
	status.text = "\n".join(lines)
	_render()


## The folder joins the launcher's mod folders; with `profile`, a new profile follows once its mods are listed.
func take_over(profile: bool) -> void:
	if not ManualFolders.add(_model.names, folder.text):
		status.text = "The folder could not be saved in the launcher settings."
		return
	_profile_waiting = profile
	_refresh_started = false
	dialog.hide()
	_screen.guard(_model.refresh)


func _model_changed() -> void:
	if _profile_waiting:
		if _model.busy:
			_refresh_started = true
		elif _refresh_started and _model.discovery_complete:
			_profile_waiting = false
			var children: Array[Dictionary] = []
			for id: String in _arrived:
				children.append({"publishedfileid": id, "sortorder": children.size()})
			WorkshopCollectionProfile.save(_model, "Mods from Steam", WorkshopCollectionsView.draft_entries(children, _model.records))
	_render()


func _ask_collection() -> void:
	var words: PackedStringArray = SteamItemList.from_text(items.text)
	_waiting_collection = words.size() == 1 and _lookup.import_collection(words[0])
	status.text = "Looking up the collection…" if _waiting_collection else "Turn on Steam names in the launcher, and put only the collection's link in the list."
	_render()


func _collection(success: bool, children: Array[Dictionary]) -> void:
	if not _waiting_collection:
		return
	_waiting_collection = false
	var ids: PackedStringArray = PackedStringArray()
	for entry: Dictionary in WorkshopCollectionsView.draft_entries(children, []):
		ids.append(LayerNames.workshop_id(str(entry["key"])))
	status.text = "The collection has %d mods." % ids.size() if success and not ids.is_empty() else "The collection is empty, private, or could not be looked up."
	if not ids.is_empty():
		items.text = ""
		add_ids(ids)
	_render()


func _pick_list(path: String) -> void:
	var ids: PackedStringArray = SteamItemList.subscribed(path)
	var absent: PackedStringArray = _without_present(ids)
	status.text = "Subscribed mods in the list: %d. Not on this computer yet: %d." % [ids.size(), absent.size()] if not ids.is_empty() \
		else "This file has no subscribed mods for Empire at War."
	add_ids(absent)


func _press_subscribed() -> void:
	var path: String = subscription_file()
	if path.is_empty():
		status.text = NO_LIST % SteamItemList.FILE_NAME
	else:
		_pick_list(path)


func _setting(key: String, otherwise: String) -> String:
	var value: Variant = _model.names.setting(key)
	return value if value is String and not str(value).is_empty() else otherwise


func _busy() -> bool:
	return setup.running or run.running


func _render() -> void:
	var busy: bool = _busy()
	start.disabled = busy or _waiting_collection
	start.text = "Start" if SteamCmdPlaces.installed() else "Get SteamCMD and start"
	cancel.disabled = not busy
	sign_out.disabled = busy or not DirAccess.dir_exists_absolute(SteamCmdPlaces.root())
	for field: LineEdit in [account, folder]:
		field.editable = not busy
	items.editable = not busy
	game.disabled = busy
	for button: Button in [subscribed, list_file, missing, collection]:
		button.disabled = busy or _waiting_collection
	use_game.visible = _game_arrived and not busy
	add_mods.visible = not _arrived.is_empty() and not busy
	new_profile.visible = add_mods.visible
	for button: Button in [use_game, add_mods, new_profile]:
		button.disabled = _model.busy


func _build() -> void:
	dialog.title = "Get files from Steam"
	dialog.ok_button_text = "Close"
	dialog.min_size = Vector2i(860, 0)
	var column: VBoxContainer = VBoxContainer.new()
	dialog.add_child(column)
	var about: Label = _text(ABOUT % "the launcher's data folder")
	about.mouse_filter = Control.MOUSE_FILTER_PASS
	about.tooltip_text = SteamCmdPlaces.root()
	column.add_child(about)
	var agreement: LinkButton = LinkButton.new()
	agreement.text = "Steam Subscriber Agreement"
	agreement.uri = AGREEMENT
	column.add_child(agreement)
	account.placeholder_text = "Steam account name (not the password)"
	account.max_length = 64
	column.add_child(account)
	game.text = "Game files: Empire at War with Forces of Corruption"
	column.add_child(game)
	column.add_child(_text("Workshop mods, as links or numbers:"))
	items.custom_minimum_size.y = 84
	column.add_child(items)
	var sources: HFlowContainer = HFlowContainer.new()
	column.add_child(sources)
	subscribed = _button(sources, "Add subscribed mods", _press_subscribed)
	var files: FileDialog = _file_dialog(FileDialog.FILE_MODE_OPEN_FILE, _pick_list)
	files.filters = PackedStringArray(["*.acf;Steam list file"])
	list_file = _button(sources, "Add from a list file…", files.popup_centered_ratio.bind(0.6))
	missing = _button(sources, "Add this profile's missing mods", func() -> void:
		status.text = "Added: %d." % add_ids(missing_ids())
		_render())
	collection = _button(sources, "Replace a collection link with its mods", _ask_collection)
	var place: HBoxContainer = HBoxContainer.new()
	column.add_child(place)
	place.add_child(_text("Folder:", false))
	folder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	place.add_child(folder)
	var folders: FileDialog = _file_dialog(FileDialog.FILE_MODE_OPEN_DIR, func(path: String) -> void: folder.text = path)
	_button(place, "Change…", func() -> void:
		if not _busy():
			folders.popup_centered_ratio(0.6))
	_status_box.custom_minimum_size.y = 84
	_status_box.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_status_box)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_box.add_child(status)
	var after: HFlowContainer = HFlowContainer.new()
	column.add_child(after)
	use_game = _button(after, "Use these game files", func() -> void:
		dialog.hide()
		_model.choose_game_folder(folder.text))
	add_mods = _button(after, "Show these mods in the launcher", take_over.bind(false))
	new_profile = _button(after, "New profile with these mods", take_over.bind(true))
	var actions: HBoxContainer = HBoxContainer.new()
	column.add_child(actions)
	start = _button(actions, "Start", press_start)
	cancel = _button(actions, "Cancel", func() -> void:
		setup.cancel()
		run.cancel())
	sign_out = _button(actions, "Sign out and delete login data", press_sign_out)


func _text(words: String, wrap: bool = true) -> Label:
	var label: Label = Label.new()
	label.text = words
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size.x = 820
	return label


func _button(parent: Control, words: String, pressed: Callable) -> Button:
	var button: Button = Button.new()
	button.text = words
	button.pressed.connect(pressed)
	parent.add_child(button)
	return button


func _file_dialog(mode: FileDialog.FileMode, picked: Callable) -> FileDialog:
	var picker: FileDialog = FileDialog.new()
	picker.file_mode = mode
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	(picker.dir_selected if mode == FileDialog.FILE_MODE_OPEN_DIR else picker.file_selected).connect(picked)
	dialog.add_child(picker)
	return picker

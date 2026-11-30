extends Node
## Offline, synthetic pictures of the 0.1.38 menus, Play, Launch tab, first-run card and Add from Steam picker (1200x800).
##   godot --path project --resolution 1200x800 res://tests/capture_menus.tscn -- --out=<folder>
## Needs a real renderer (not --headless). Writes <folder>/*.png.
## Refuses to run unless EAWR_CAPTURE_SANDBOX=1: it writes launcher settings and a release listing into user://, so run it
## only with an isolated user-data folder (on a rig host: the lab APPDATA). The files it touches are restored afterwards.

const LONG_NAME: String = "Remake 4.0 + FFT - Patched"

var _out: String = ""
var _main: Control = null
var _manager: ManagerScreen = null
var _saved: Dictionary[String, PackedByteArray] = {}
var _absent: Array[String] = []


func _ready() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
	_capture.call_deferred()


func _capture() -> void:
	if _out.is_empty() or DisplayServer.get_name() == "headless":
		print("CAPTURE-NEEDS --out=<folder> and a renderer")
		get_tree().quit(2)
		return
	if OS.get_environment("EAWR_CAPTURE_SANDBOX") != "1":
		print("CAPTURE-REFUSED set EAWR_CAPTURE_SANDBOX=1 and use an isolated user-data folder (APPDATA)")
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(_out)
	_main = (load("res://main.tscn") as PackedScene).instantiate() as Control
	get_tree().root.add_child(_main)
	get_tree().root.size = Vector2i(1200, 800)
	_manager = _main.get_node("%Manager") as ManagerScreen
	_fill(_manager, true)
	_header_and_strip()
	await _frames()
	print("CAPTURE-READY")
	_hide_dialogs()
	await _save("main-play-enabled")
	var editor: LoadOrderEditor = _manager.get_node("%LoadOrder") as LoadOrderEditor
	var sample: Dictionary = _manager.model.records[0]
	sample["metadata"] = {"modinfo": {"version": "1.5.5", "summary": "A synthetic mod summary for the details pane."}}
	var sample_image: Image = Image.create(120, 120, false, Image.FORMAT_RGBA8)
	sample_image.fill(Color("52799b"))
	editor.extras.icons.apply({"key": str(sample["key"]), "small": sample_image, "large": sample_image,
		"source": "sample.png", "dimensions": Vector2i(512, 512)})
	_manager.model.layer_rows = _manager.model.records.duplicate(true)
	editor.render()
	editor._selected = 0
	editor.extras.show_details()
	await _save("details-summary-and-icon")
	editor._selected = 1
	editor.extras.show_details()
	await _save("details-no-summary-or-icon")
	_capture_list_and_gif(editor)
	await _save("list-base-game-broken-and-layers")
	_manager.model.records[2]["state"] = "installed"
	_manager.model.records[0]["state"] = "installed"
	var zip_import: ZipImportController = _manager.get_node("ZipImport") as ZipImportController
	zip_import._plan = {"title": "Thrawns Revenge 3.1"}
	zip_import._complete({"ok": true, "name": "ThrawnsRevenge31", "path": "<synthetic>/Corruption/Mods/ThrawnsRevenge31"})
	await _save("zip-result")
	zip_import.result_line.hide()
	_manager.model.client.hello_result = {"protocol": {"major": 1, "minor": 11}, "capabilities": ["records.index", "records.get", "records.cancel"]}
	var records_view: RecordsView = _manager.get_node("%Records") as RecordsView
	var record_tabs: TabContainer = records_view.get_parent() as TabContainer
	record_tabs.set_tab_hidden(records_view.get_index(), false)
	record_tabs.current_tab = records_view.get_index()
	records_view.records.note = "Records: 18,204 objects indexed"
	records_view.records.total = 18204
	records_view.records.counts = {"own": 95370}
	records_view.render()
	await _save("records-v7")
	record_tabs.current_tab = 0
	zip_import.result_line.hide()
	zip_import.order.revert_order()
	_manager.model.service_locks = {"synthetic": [1]}
	_manager.model.profiles = [{"id": "synthetic", "name": LONG_NAME, "status": "ok"}]
	_manager.render()
	_manager.model.changed.emit()
	await _frames()
	await _save("main-profile-label-in-use-by-instance-1")
	var picker: OptionButton = _manager.get_node("TopBar/ProfilePicker") as OptionButton
	picker.show_popup()
	await _frames()
	await _save("profile-dropdown-open")
	picker.get_popup().hide()
	_manager.model.service_locks = {}
	_manager.render()
	_manager.model.changed.emit()
	await _frames()
	var details: TabContainer = _manager.get_node("%Details") as TabContainer
	for index: int in details.get_tab_count():
		if details.get_tab_title(index) == "Launch" or details.get_child(index).name == "Launch":
			details.current_tab = index
	await _frames()
	await _save("launch-tab-no-mode-no-render-thread")
	details.current_tab = 0
	await _popup("menu-profile-open", "ProfileMenu", -1)
	await _popup("menu-profile-hover-item", "ProfileMenu", 2)
	await _popup("menu-profile-pressed-item", "ProfileMenu", 2, true)
	await _popup("menu-workshop-open", "WorkshopMenu", -1)
	await _popup("menu-workshop-hover-item", "WorkshopMenu", 1)
	await _popup("menu-workshop-pressed-item", "WorkshopMenu", 1, true)
	_manager.model.busy = true
	_manager.render()
	await _popup("menu-profile-disabled-busy", "ProfileMenu", -1)
	await _popup("menu-workshop-disabled-busy", "WorkshopMenu", -1)
	await _frames()
	await _save("main-play-disabled-busy")
	_manager.model.busy = false
	_manager.render()
	(_manager.get_node("%Play") as Control).grab_focus()
	await _frames()
	await _save("main-play-focused")
	(_manager.get_node("TopBar/ProfileMenu") as Control).grab_focus()
	await _frames()
	await _save("main-profile-menu-focused")
	_fill(_manager, false)
	_manager.model.first_run = true
	_manager.render()
	await _frames()
	_hide_dialogs()
	await _save("firstrun-1-card-empty")
	var card: FirstRunCard = _manager.first_run_card
	card.picks.set_keys(["workshop:1770851727", "workshop:2794270450"] as Array[String])
	(_manager.get_node("%PicksName") as LineEdit).text = "My first profile"
	card.update()
	await _frames()
	await _save("firstrun-2-card-with-picks")
	card.picker.open(_manager.model, card.picks.keys_low_to_high(), card.picks.chains, _manager.get_node("%AddFromSteam") as Button)
	await _frames()
	await _save("firstrun-3-picker-ok")
	card.picker.picks.set_keys(["workshop:2794270450", "workshop:1770851727"] as Array[String])
	await _frames()
	await _save("firstrun-4-picker-warning")
	card.picker.picks.set_keys(["workshop:2794270450"] as Array[String])
	await _frames()
	await _save("firstrun-5-picker-one-pick-hugs-content")
	card.picker.hide()
	await _frames()
	_fill(_manager, true)
	await _capture_dialogs()
	await _clash_dialog()
	_sheet_c2(_manager)
	await _frames()
	await _save("c2-controls-states")
	_sheet_controls(_manager)
	await _frames()
	await _save("controls-states")
	_restore()
	get_tree().quit(0)


func _capture_dialogs() -> void:
	var index: int = 0
	for node: Node in _main.find_children("*", "AcceptDialog", true, false):
		var dialog: AcceptDialog = node as AcceptDialog
		if dialog == null or dialog is FileDialog or str(dialog.name).begins_with("@"):
			continue
		_hide_dialogs()
		dialog.popup_centered()
		await _frames()
		await _save("dialog-%02d-%s" % [index, str(dialog.name).to_snake_case()])
		dialog.hide()
		index += 1


## Remembers a file's bytes (or that it was absent) before the capture changes it.
func _remember(path: String) -> void:
	if FileAccess.file_exists(path):
		_saved[path] = FileAccess.get_file_as_bytes(path)
	else:
		_absent.append(path)


func _restore() -> void:
	for path: String in _absent:
		DirAccess.remove_absolute(path)
	for path: String in _saved:
		var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if file != null:
			file.store_buffer(_saved[path])
			file.close()


func _header_and_strip() -> void:
	var updates: UpdatesPanel = _main.get("_updates")
	var header: HeaderController = _main.get("_header")
	var client: UpdateClient = updates.client
	_remember(UpdateSettings.SETTINGS_PATH)
	_remember(client.store.root.path_join("listing.json"))
	client.installed_version = "0.3.8"
	client.settings.set_enabled(true)
	var listing: String = JSON.stringify([{"tag_name": "v0.3.8", "published_at": "2026-11-27T10:00:00Z"}])
	DirAccess.make_dir_recursive_absolute(client.store.root)
	var file: FileAccess = FileAccess.open(client.store.root.path_join("listing.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(listing)
		file.close()
	client.settings.record_check(int(Time.get_unix_time_from_system()) - 3600, "")
	header.show_hello({"game_release": "0.3.8", "service_version": "0.3.8", "engine_build": "0.3.8+956f27101690+gcsync2",
		"protocol": {"major": 1, "minor": 14}})
	header.set_connection("ready", "")
	client.manifest = {"version": "0.1.38"}
	updates._refresh()


func _fill(manager: ManagerScreen, with_profile: bool) -> void:
	var model: ManagerModel = manager.model
	model.client.state = ModsServiceClient.State.READY
	model.game = {"root": "<synthetic>/game", "kind": "synthetic"}
	model.game_checked = true
	model.discovery_complete = true
	model.loaded = true
	model.first_run = false
	model.records.clear()
	var names: Array[String] = ["Empire at War: Remake 4.0", "Remake 4.0 FFT patch", "Thrawns Revenge 3.1"]
	var keys: Array[String] = ["workshop:1770851727", "workshop:2794270450", "workshop:3229239424"]
	var layers: Array[Dictionary] = []
	for index: int in 3:
		model.records.append({"key": keys[index], "name": names[index], "root": "<synthetic>/Demo%s" % index, "kind": "workshop",
			"state": "installed", "version": "1.0", "why": "player", "parents": [], "modinfo": {"name": names[index]}})
		layers.append({"key": keys[index], "root": "<synthetic>/Demo%s" % index})
	model.layer_rows = model.records.duplicate(true)
	if with_profile:
		model.selected_status = "ok"
		model.selected_launchable = true
		model.selected = {"id": "synthetic", "name": LONG_NAME, "layers": layers, "order_source": "player",
			"separators": [], "launch": {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": null}}
		model.profiles = [{"id": "synthetic", "name": LONG_NAME, "status": "ok"}]
	else:
		model.selected = {}
		model.profiles = []
		model.selected_launchable = false
	manager.render()
	model.changed.emit()


## List with the base-game rows and a broken mod; Details of a two-layer chain whose picture is a .gif (first frame).
func _capture_list_and_gif(editor: LoadOrderEditor) -> void:
	var records: Array[Dictionary] = _manager.model.records
	records[2]["state"] = "broken"
	records[0]["state"] = "needs-update"
	records[1]["parents"] = [str(records[0]["key"])]
	var folder: String = OS.get_user_data_dir().path_join("capture-gif-mod")
	DirAccess.make_dir_recursive_absolute(folder)
	var file: FileAccess = FileAccess.open(folder.path_join("logo.gif"), FileAccess.WRITE)
	file.store_buffer(_demo_gif())
	file.close()
	records[1]["root"] = folder
	var loaded: Dictionary = editor.extras.icons.load_now({"key": str(records[1]["key"]), "root": folder})
	editor.extras.icons.apply(loaded)
	_manager.model.layer_rows = records.duplicate(true)
	editor._rows_signature = {}
	editor.render()
	editor._selected = 1
	editor.extras.show_details()


## 64x64 gif, two frames: the first a colour gradient, the second solid; the picture must show the gradient.
func _demo_gif() -> PackedByteArray:
	var out: PackedByteArray = "GIF89a".to_ascii_buffer() + PackedByteArray([64, 0, 64, 0, 0xF7, 0, 0])
	for index: int in 256:
		out.append_array(PackedByteArray([index, 255 - index, 160]))
	for frame: int in 2:
		out.append_array(PackedByteArray([0x2C, 0, 0, 0, 0, 64, 0, 64, 0, 0, 8]))
		var codes: Array[int] = []
		for at: int in 4096:
			if at % 2 == 0:
				codes.append(256)
			codes.append(((at % 64) + (at / 64)) * 2 if frame == 0 else 40)
		codes.append(257)
		var data: PackedByteArray = PackedByteArray()
		var buffer: int = 0
		var held: int = 0
		for code: int in codes:
			buffer |= code << held
			held += 9
			while held >= 8:
				data.append(buffer & 0xFF)
				buffer >>= 8
				held -= 8
		if held > 0:
			data.append(buffer & 0xFF)
		var at: int = 0
		while at < data.size():
			var length: int = mini(255, data.size() - at)
			out.append(length)
			out.append_array(data.slice(at, at + length))
			at += length
		out.append(0)
	out.append(0x3B)
	return out


func _popup(name: String, button_name: String, focus_index: int, pressed: bool = false) -> void:
	var button: MenuButton = _manager.get_node("TopBar/" + button_name) as MenuButton
	var popup: PopupMenu = button.get_popup()
	var origin: Vector2i = Vector2i(button.get_global_rect().position + Vector2(0, button.size.y + 2))
	popup.popup(Rect2i(origin, Vector2i(0, 0)))
	await _frames()
	if focus_index >= 0:
		popup.set_focused_item(focus_index)
	if pressed:
		TopMenus.set_popup_pressed(popup, true)
	await _frames()
	await _save(name)
	popup.hide()
	await _frames()


## Real nodes of the screen, copied once per state. A still picture cannot hold a mouse, so hover and pressed copies
## wear the style the button really uses for that state (read from its own theme).
func _sheet_controls(manager: ManagerScreen) -> void:
	_hide_dialogs()
	var sheet: ColorRect = ColorRect.new()
	sheet.color = Color("2e2e2e")
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_tree().root.add_child(sheet)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.position = Vector2(24, 12)
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 8)
	sheet.add_child(grid)
	for heading: String in ["Control", "Normal", "Hover", "Pressed", "Disabled"]:
		var label: Label = Label.new()
		label.text = heading
		grid.add_child(label)
	var real: Array[Array] = [["Profile menu", "TopBar/ProfileMenu"], ["Workshop menu", "TopBar/WorkshopMenu"], ["Add from zip", "TopBar/AddZip"],
		["PLAY", "TopBar/Play"], ["Create suggested", "%Create"], ["New profile", "%Skip"],
		["Add from Steam", "%AddFromSteam"], ["Add from zip", "%AddFromZip"], ["Create profile from picks", "%CreateFromPicks"]]
	for row: Array in real:
		var path: String = str(row[1])
		_row(grid, str(row[0]), func() -> Button: return (manager.get_node(path) as Button).duplicate(0) as Button)
	var picker_tools: Array[Array] = [["Picker: up", "↑"], ["Picker: down", "↓"], ["Picker: remove", "✕"],
		["Picker: Fix order", "Fix order"], ["Picker: Add 2 mods", "Add 2 mods"], ["Picker: Cancel", "Cancel"]]
	for row: Array in picker_tools:
		var text: String = str(row[1])
		_row(grid, str(row[0]), func() -> Button:
			var button: Button = Button.new()
			button.text = text
			if text.length() == 1:
				button.custom_minimum_size = Vector2(32, 0)
			if text.begins_with("Add "):
				PrimaryStyle.apply(button)
			return button)


func _sheet_c2(manager: ManagerScreen) -> void:
	var sheet: ColorRect = ColorRect.new()
	sheet.color = Color("2e2e2e")
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_tree().root.add_child(sheet)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.position = Vector2(24, 24)
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 12)
	sheet.add_child(grid)
	for title: String in ["Control", "Normal", "Hover", "Pressed", "Disabled"]:
		var heading: Label = Label.new()
		heading.text = title
		grid.add_child(heading)
	for row: Array in [["New profile", "%Skip"], ["Create suggested", "%Create"]]:
		var path: String = str(row[1])
		_row(grid, str(row[0]), func() -> Button: return (manager.get_node(path) as Button).duplicate(0) as Button)
	var label: Label = Label.new()
	label.text = "Zip folder link"
	grid.add_child(label)
	var original: LinkButton = (manager.get_node("ZipImport") as ZipImportController).path_link
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var link: LinkButton = original.duplicate(0) as LinkButton
		link.text = "…\\Corruption\\Mods\\Example"
		link.disabled = state == "disabled"
		grid.add_child(link)
		if state == "hover" or state == "pressed":
			link.add_theme_color_override("font_color", link.get_theme_color("font_%s_color" % state))


## The zip name-clash prompt over the dimmed window (mock-up v7 frame 3).
func _clash_dialog() -> void:
	var zip: ZipImportController = _manager.get_node("ZipImport") as ZipImportController
	zip.clash_body.text = "“RaW” is already in the game's Mods folder.\nReplacing it deletes the old copy and puts the new one in its place. The old copy is gone for good."
	zip.keep_both_button.text = "Keep both (RaW 2)"
	zip.clash_dialog.popup_centered(Vector2i(550, 200))
	zip.clash_dialog.get_cancel_button().grab_focus()
	await _frames()
	await _save("clash-dialog-dimmed")
	zip.clash_dialog.hide()
	await _frames()


func _row(grid: GridContainer, caption: String, make: Callable) -> void:
	var label: Label = Label.new()
	label.text = caption
	grid.add_child(label)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var button: Button = make.call()
		button.disabled = state == "disabled"
		grid.add_child(button)
		if state == "hover" or state == "pressed":
			button.add_theme_stylebox_override("normal", button.get_theme_stylebox(state))
			button.add_theme_color_override("font_color", button.get_theme_color("font_%s_color" % state))


func _hide_dialogs() -> void:
	for node: Node in _main.find_children("*", "Window", true, false):
		if node != _manager.first_run_card.picker and not (node is PopupMenu):
			(node as Window).hide()


func _frames() -> void:
	for frame: int in 6:
		await get_tree().process_frame


func _save(name: String) -> void:
	await _frames()
	RenderingServer.force_draw()
	var error: Error = get_tree().root.get_texture().get_image().save_png(_out.path_join(name + ".png"))
	print("CAPTURE-PNG ", name, " ", error)

class_name UpdatesPanel
extends VBoxContainer
## The Updates strip on the main screen. With the switch off it shows one line and nothing else
## runs. Plain texts only; every control is a normal focusable button in layout order.

signal restart_requested(version: String)
## The strip's data changed (phase, failure, progress, the known update).
signal state_changed

var client: UpdateClient
## Returns "" when it is safe to switch versions, else the reason (a game is running or pending).
var activation_blocker: Callable = Callable()
## Transcript playback suppresses automatic network access.
var startup_checks_allowed: bool = true

var _switch: CheckButton = CheckButton.new()
var _channel: OptionButton = OptionButton.new()
var _kit: OptionButton = OptionButton.new()
var _access: PrivateAccessBox = null
var _access_button: Button = Button.new()
var _private_note: Label = Label.new()
var _confirm: ConfirmationDialog = ConfirmationDialog.new()
var _status: Label = Label.new()
var _notes: Label = Label.new()
var _check: Button = Button.new()
var _fetch: Button = Button.new()
var _install: Button = Button.new()
var _back: Button = Button.new()
var _busy: bool = false
## "idle", "checking", "downloading" or "installing": what the strip shows while work is running.
var phase: String = "idle"
## The last failure in words for the strip ("" = none). A new action clears it.
var failure: String = ""
## Share of the archive that is on disk while downloading, -1 when unknown.
var progress: float = -1.0
var _retry: Callable = Callable()
var _cancelled_by_player: bool = false
var _startup_checked: bool = false
var _startup_notice: Label = Label.new()


func _init(update_client: UpdateClient) -> void:
	client = update_client


func _ready() -> void:
	add_child(client)
	client.status_changed.connect(_set_status)
	client.download.progressed.connect(_on_progress)
	var row: HBoxContainer = HBoxContainer.new()
	add_child(row)
	_switch.text = "Check for updates"
	_switch.button_pressed = client.settings.enabled()
	_switch.toggled.connect(_on_switch)
	row.add_child(_switch)
	_channel.add_item("Stable")
	_channel.add_item("Preview")
	_channel.add_item("Private")
	_channel.tooltip_text = "Stable: tested releases. Preview: newer builds that are tried first."
	_channel.item_selected.connect(_on_channel)
	row.add_child(_channel)
	_kit.item_selected.connect(_on_kit)
	row.add_child(_kit)
	var actions: HBoxContainer = HBoxContainer.new()
	for pair: Array in [[_check, "Check now", check_now, row], [_fetch, "Download", _on_fetch, actions],
			[_install, "Install and restart", _on_install, actions], [_back, "Go back to the previous version", _on_back, actions]]:
		var button: Button = pair[0]
		button.text = str(pair[1])
		var handler: Callable = pair[2]
		button.pressed.connect(handler)
		var parent: HBoxContainer = pair[3]
		parent.add_child(button)
	add_child(actions)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	var testing: Label = Label.new()
	testing.text = "TESTING"
	testing.add_theme_font_size_override("font_size", 12)
	add_child(testing)
	_access_button.text = "Private test kits..."
	_access_button.pressed.connect(func() -> void: _access.toggle())
	add_child(_access_button)
	_access_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_access = PrivateAccessBox.new(client.settings)
	_access.saved.connect(_refresh)
	_access.remove_requested.connect(_on_remove_access)
	add_child(_access)
	_private_note.text = "Private test kit: builds for invited testers only. They may be broken, are not supported, and may not " 		+ "load profiles or saves of the public builds. Do not share them."
	_private_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_private_note)
	add_child(_confirm)
	_notes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_notes)
	_startup_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_startup_notice)
	_show_startup_notice()
	_refresh()


## Called with the game release the service reports. A managed folder that reached this point is confirmed;
## a portable launcher hands over to the selected managed version (at most twice without a confirmation).
func set_installed(version: String, player_root: String) -> void:
	if UpdateVersion.is_valid(version):
		client.installed_version = version.trim_prefix("v")
	var running: String = client.store.running_version(player_root)
	client.running_folder = running
	if not running.is_empty():
		client.store.confirm(running)
		# The confirmed version is running: everything except it, the selected version and N-1 can go.
		client.store.cleanup(PackedStringArray([running]))
	elif client.settings.enabled():
		var selected: Dictionary = client.store.read_pointer("current.json")
		if not selected.is_empty() and client.store.pending_confirm() == str(selected["version"]) \
				and client.store.note_handoff() <= 2:
			restart_requested.emit(str(selected["version"]))
			return
	if startup_checks_allowed and not _startup_checked and not _busy and client.settings.enabled() \
			and client.settings.check_on_start() and client.installed_version != "0.0.0":
		_startup_checked = true
		_run_check(false)


func show_message(text: String) -> void:
	_status.text = text


func _refresh() -> void:
	var on: bool = client.settings.enabled()
	var ready: bool = not client.manifest.is_empty()
	_channel.visible = true
	_channel.set_item_disabled(2, not client.settings.private_ready())
	_channel.selected = ["stable", "preview", "private"].find(client.settings.channel())
	var private: bool = on and client.settings.channel() == "private"
	_private_note.visible = private
	if not on:
		_access.visible = false
	_fill_kits(private)
	# A kit lives in a folder named by its whole tag, so ask the client for the folder, never the bare version.
	var staged: bool = ready and client.store.is_verified(client.folder_name())
	var live: bool = on or client.manual_while_off
	_fetch.visible = live and ready and not staged
	_install.visible = live and ready and staged
	_back.visible = on and not client.store.read_pointer("previous.json").is_empty()
	_channel.disabled = _busy
	_startup_notice.visible = on and not _startup_notice.text.is_empty()
	for button: Button in [_check, _fetch, _install, _back]:
		button.disabled = _busy
	if not live:
		_status.text = "Updates are off."
	if not on:
		if client.manifest.is_empty():
			_notes.text = ""
	state_changed.emit()


func _set_status(text: String) -> void:
	_status.text = text


func _on_switch(pressed: bool) -> void:
	client.settings.set_enabled(pressed)
	client.manual_while_off = false
	failure = ""
	if pressed:
		_show_startup_notice()
		_run_check(true)
	else:
		client.download.cancel()
		client.candidate = {}
		client.manifest = {}
		phase = "idle"
		progress = -1.0
	_refresh()


func _show_startup_notice() -> void:
	if client.settings.take_startup_notice():
		_startup_notice.text = "The launcher checks GitHub for new versions at startup. Turn off 'Check for updates' above to stop these checks. Downloads and installation only start when you click their buttons."


func _on_channel(index: int) -> void:
	var target: String = ["stable", "preview", "private"][index]
	if target == "private" and not client.settings.private_ready():
		_refresh()
		return
	var reason: String = client.leave_reason() if client.settings.channel() == "private" and target != "private" else ""
	if reason.is_empty():
		_apply_channel(target)
	else:
		_ask(reason, func() -> void: _apply_channel(target))


func _apply_channel(target: String) -> void:
	client.settings.set_channel(target)
	client.manifest = {}
	client.candidate = {}
	client.kits = []
	_notes.text = ""
	failure = ""
	_refresh()
	# The strip follows the chosen channel: look at the new one right away.
	if client.settings.enabled() or target == "private":
		_run_check(true)


func _on_remove_access() -> void:
	var reason: String = client.leave_reason() if client.settings.channel() == "private" else ""
	var forget: Callable = func() -> void:
		client.settings.clear_private_access()
		client.manifest = {}
		client.candidate = {}
		client.kits = []
		_notes.text = ""
		_access.refresh()
		_refresh()
	if reason.is_empty():
		forget.call()
	else:
		_ask(reason, forget)


func _on_kit(index: int) -> void:
	if _busy or index < 0 or index >= client.kits.size():
		return
	_busy = true
	_refresh()
	var result: Dictionary = await client.select_kit(str(client.kits[index]["tag"]))
	_busy = false
	if result.get("update") == true:
		_show_notes()
	_refresh()


func _fill_kits(private: bool) -> void:
	UpdatePanelHelpers.fill_kits(_kit, client, private, _busy)


## Asks `question`; `on_yes` runs only on an explicit yes. A no leaves everything as it was and, when `declined` is
## given, says so in the status line.
func _ask(question: String, on_yes: Callable, declined: String = "", on_decline: Callable = Callable()) -> void:
	UpdatePanelHelpers.disconnect_all(_confirm.confirmed)
	UpdatePanelHelpers.disconnect_all(_confirm.canceled)
	_confirm.dialog_text = question
	_confirm.confirmed.connect(on_yes, CONNECT_ONE_SHOT)
	var on_no: Callable = func() -> void:
		if on_decline.is_valid():
			on_decline.call()
		if not declined.is_empty():
			_status.text = declined
		_refresh()
	_confirm.canceled.connect(on_no, CONNECT_ONE_SHOT)
	_confirm.popup_centered()


func _show_notes() -> void:
	var private: bool = UpdateData.flag(client.candidate.get("private"))
	_notes.text = "%s%s\n%s" % ["Private test kit " if private else "", client.manifest["version"], client.release_notes()]


func _run_check(manual: bool) -> void:
	if _busy:
		return
	if not UpdateVersion.is_valid(client.installed_version) or client.installed_version == "0.0.0":
		_status.text = "The installed version is not known yet."
		return
	_busy = true
	failure = ""
	phase = "checking"
	_retry = check_now
	_refresh()
	var result: Dictionary = await client.check(manual)
	_busy = false
	phase = "idle"
	if result.get("ok") != true:
		failure = ("Could not check for updates: %s" % str(result.get("error", "")).trim_suffix(".")) if manual \
			else UpdateNotice.FAILED_TEXT
	if result.get("update") == true:
		_show_notes()
		if not manual:
			_offer_startup_update()
	_refresh()


## After the startup check found a newer version on the selected channel: one question. Yes downloads and installs
## through the normal flow; No remembers this version so only a newer one asks again. A manual check never asks.
func _offer_startup_update() -> void:
	var version: String = str(client.manifest.get("version", ""))
	if version.is_empty() or client.settings.dismissed_version() == version:
		return
	var question: String = "Update ready: %s on %s. Update now?" % [version, client.settings.channel()]
	_ask(question, _update_now, "", func() -> void: client.settings.set_dismissed_version(version))


func _update_now() -> void:
	_retry = _update_now
	failure = ""
	await _fetch_confirmed(false)
	if not client.manifest.is_empty() and client.store.is_verified(client.folder_name()) and failure.is_empty():
		_install_confirmed(false)


func _on_fetch() -> void:
	await _fetch_confirmed(false)


## Downloads; when the client wants an explicit yes first (an older kit, a public build over a kit) it asks and,
## on a yes, downloads again as confirmed.
func _fetch_confirmed(confirmed: bool) -> void:
	_busy = true
	_cancelled_by_player = false
	phase = "downloading"
	progress = -1.0
	_refresh()
	var result: Dictionary = await client.fetch_and_stage(confirmed)
	_busy = false
	phase = "idle"
	progress = -1.0
	if result.get("confirm") != null:
		_ask(str(result["confirm"]), func() -> void: _fetch_confirmed(true), "Download cancelled. Nothing was changed.")
	elif result.get("ok") != true:
		if _cancelled_by_player:
			_status.text = "Download cancelled. Nothing was changed."
		else:
			failure = "Update failed: %s" % str(result.get("error", "")).trim_suffix(".")
	_refresh()


func _on_install() -> void:
	_install_confirmed(false)


func _install_confirmed(confirmed: bool) -> void:
	var blocker: String = str(activation_blocker.call()) if activation_blocker.is_valid() else ""
	if not blocker.is_empty():
		_status.text = blocker
		failure = "Update not installed: %s" % blocker
		_retry = func() -> void: _install_confirmed(false)
		_refresh()
		return
	phase = "installing"
	_refresh()
	var result: Dictionary = client.activate(confirmed)
	phase = "idle"
	if result["ok"]:
		restart_requested.emit(str(result["version"]))
	elif result.get("confirm") != null:
		_ask(str(result["confirm"]), func() -> void: _install_confirmed(true), "Install cancelled. Nothing was changed.")
	else:
		failure = "Update failed: %s" % str(result.get("error", "")).trim_suffix(".")
		_retry = func() -> void: _install_confirmed(false)
	_refresh()


func _on_back() -> void:
	var blocker: String = str(activation_blocker.call()) if activation_blocker.is_valid() else ""
	if not blocker.is_empty():
		_status.text = blocker
	elif client.store.rollback():
		restart_requested.emit(str(client.store.read_pointer("current.json").get("version", "")))
	else:
		_status.text = "There is no previous version to go back to."


## The strip's Check now. With automatic checks off this grants the session one manual round (check, then
## download and install on request); nothing runs by itself.
func check_now() -> void:
	if not client.settings.enabled():
		client.manual_while_off = true
	_run_check(true)


## The strip's Update now: download, verify, then install (the same flow as the startup question's Yes).
func update_now() -> void:
	if _busy or client.manifest.is_empty():
		return
	_update_now()


func cancel_download() -> void:
	if phase == "downloading":
		_cancelled_by_player = true
		client.download.cancel()


func retry() -> void:
	failure = ""
	if _retry.is_valid():
		_retry.call()
	else:
		check_now()


func _on_progress(fraction: float) -> void:
	if absf(fraction - progress) >= 0.01 or fraction >= 1.0:
		progress = fraction
		state_changed.emit()

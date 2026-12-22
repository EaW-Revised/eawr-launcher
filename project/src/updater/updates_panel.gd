class_name UpdatesPanel
extends VBoxContainer

signal restart_requested(version: String)
signal state_changed

var client: UpdateClient
## Returns "" when it is safe to switch versions, else the reason (a game is running or pending).
var activation_blocker: Callable = Callable()
## Transcript playback suppresses automatic network access.
var startup_checks_allowed: bool = true
var shell_open: Callable = OS.shell_open

var _switch: CheckButton = CheckButton.new()
var _channel: OptionButton = OptionButton.new()
var _kit: OptionButton = OptionButton.new()
var _access: PrivateAccessBox = null
var _access_button: Button = Button.new()
var _private_note: Label = Label.new()
var _confirm: ConfirmationDialog = ConfirmationDialog.new()
var _status: Label = Label.new()
var _notes: ReleaseNotesBox = ReleaseNotesBox.new()
var _check: Button = Button.new()
var _fetch: Button = Button.new()
var _install: Button = Button.new()
var _busy: bool = false
var phase: String = "idle"
var failure: String = ""
var progress: float = -1.0
var _retry: Callable = Callable()
var _cancelled_by_player: bool = false
var _startup_checked: bool = false
var _handed_over: bool = false # one cleanup per start: "Try again" says hello again
var _startup_notice: Label = Label.new()

func _init(update_client: UpdateClient) -> void:
	client = update_client

func _ready() -> void:
	add_child(client)
	client.status_changed.connect(_set_status)
	client.download.progressed.connect(_on_progress)
	client.download.checking_file.connect(_set_download_phase.bind("verifying"))
	client.download.transfer_started.connect(_set_download_phase.bind("downloading"))
	client.stager.progressed.connect(_on_stage_progress)
	var row: HBoxContainer = HBoxContainer.new()
	add_child(row)
	_switch.text = "Check for updates"
	_switch.button_pressed = client.settings.enabled()
	_switch.toggled.connect(_on_switch)
	row.add_child(_switch)
	_channel.add_item("Stable")
	_channel.add_item("Preview")
	_channel.add_item("Private")
	_channel.tooltip_text = "Stable: tested releases. Preview: newer builds that are tried first." if client.blocker.is_empty() else client.blocker
	_channel.item_selected.connect(_on_channel)
	row.add_child(_channel)
	_kit.item_selected.connect(_on_kit)
	row.add_child(_kit)
	var actions: HBoxContainer = HBoxContainer.new()
	for pair: Array in [[_check, "Check now", check_now, row], [_fetch, UpdatePageFlow.button_text(client, "Download"), _on_fetch, actions],
			[_install, "Install and restart", _on_install, actions]]:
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
	add_child(_notes)
	_startup_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_startup_notice)
	_show_startup_notice()
	_refresh()

## Called with the game release the service reports. A managed folder that reached this point is confirmed;
## a portable launcher hands over to its own selected version when that is newer (UpdateHandover).
func set_installed(version: String, player_root: String, native_log: String = "") -> void:
	if UpdateVersion.is_valid(version):
		client.installed_version = version.trim_prefix("v")
	var recovery: String = UpdateImageFlow.on_start(client)
	if not recovery.is_empty():
		push_error("eawr-updater: " + recovery)
		_status.text = "The previous AppImage could not be recovered. " + recovery
		return
	var target: Dictionary = {} if _handed_over else UpdateHandover.on_start(client, player_root, native_log)
	_handed_over = true
	if not target.is_empty():
		_status.text = "Starting the updated version %s..." % str(target["version"])
		restart_requested.emit(str(target["version"]))
		return
	_refresh()  # the kit's release is known now, and with it the channel shown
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
	UpdatePanelHelpers.fill_kits(_kit, client, private, _busy)
	# A kit lives in a folder named by its whole tag, so ask the client for the folder, never the bare version.
	var staged: bool = ready and UpdatePanelHelpers.is_staged(client)
	var live: bool = (on or client.manual_while_off) and client.blocker.is_empty()
	_fetch.visible = live and ready and not staged
	_install.visible = live and ready and staged
	_channel.disabled = _busy or not client.blocker.is_empty()  # a choice could not be saved there
	_startup_notice.visible = on and not _startup_notice.text.is_empty()
	for button: Button in [_check, _fetch, _install]:
		button.disabled = _busy or not client.blocker.is_empty()
	if not live:
		_status.text = "Updates are off." if client.blocker.is_empty() else client.blocker
	if not on:
		if client.manifest.is_empty():
			# No notes loaded: a failed manual check's line stands in their place.
			_notes.text = failure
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
		client.stager.cancel()
		client.candidate = {}
		client.manifest = {}
		phase = "idle"
		progress = -1.0
	_refresh()


func _show_startup_notice() -> void:
	if client.blocker.is_empty() and client.settings.take_startup_notice():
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
	UpdateDowngrade.choose_channel(client, target)
	client.manifest = {}
	client.candidate = {}
	client.kits = []
	_notes.text = ""
	failure = ""
	_refresh()
	# The strip follows the chosen channel: look at the new one right away.
	if client.settings.enabled() or target == "private":
		await _run_check(true)
		if UpdateDowngrade.is_switch(client.candidate):
			_update_now()  # choosing the other channel asks right away (launcher#223, #226)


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


## Asks `question`; `on_yes` runs only on an explicit yes. A no leaves everything as it was and, when `declined` is
## given, says so in the status line.
func _ask(question: String, on_yes: Callable, declined: String = "", on_decline: Callable = Callable()) -> void:
	UpdatePanelHelpers.ask(_confirm, question, on_yes, func() -> void:
		if on_decline.is_valid():
			on_decline.call()
		if not declined.is_empty():
			_status.text = declined
		_refresh())


func _show_notes() -> void:
	var private: bool = UpdateData.flag(client.candidate.get("private"))
	_notes.text = "%s%s\n%s" % ["Private test kit " if private else "", client.manifest["version"], client.release_notes()]


func _run_check(manual: bool) -> void:
	if _busy or not client.blocker.is_empty():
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
	# Going back is never pushed at startup: the strip offers it.
	if version.is_empty() or client.settings.dismissed_version() == version \
			or UpdateDowngrade.is_downgrade(client.candidate):
		return
	_ask(UpdatePageFlow.question(client, version), _update_now, "", func() -> void: client.settings.set_dismissed_version(version))


func _update_now(confirmed: bool = false) -> void:
	_retry = _update_now
	failure = ""
	# A switch is one question, then download, install and restart.
	if not confirmed and UpdateDowngrade.is_switch(client.candidate) and not client.confirm_reason().is_empty():
		_ask(client.confirm_reason(), _update_now.bind(true), UpdateDowngrade.stay_text(client.candidate))
		return
	await _fetch_confirmed(confirmed)
	if not client.manifest.is_empty() and UpdatePanelHelpers.is_staged(client) and failure.is_empty():
		_install_confirmed(confirmed)


func _on_fetch() -> void:
	await _fetch_confirmed(false)


## Downloads; when the client wants an explicit yes first (an older kit, a public build over a kit) it asks and,
## on a yes, downloads again as confirmed.
func _fetch_confirmed(confirmed: bool) -> void:
	if UpdatePageFlow.opened(self): return
	_busy = true
	_cancelled_by_player = false
	phase = "verifying"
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


## The strip's Check now. With automatic checks off this grants the session one manual round (check, then
## download and install on request); nothing runs by itself.
func check_now() -> void:
	if not client.settings.enabled():
		client.manual_while_off = true
	_run_check(true)


## The strip's Update now: download, verify, then install (the same flow as the startup question's Yes). With
## automatic checks off and no update loaded yet, it first runs one manual check, as Check now does.
func update_now() -> void:
	if _busy:
		return
	if client.manifest.is_empty():
		if client.settings.enabled():
			return
		await check_and_wait()
		if client.manifest.is_empty() or not failure.is_empty():
			return
	_update_now()


## One manual check (as Check now), awaited until it is over.
func check_and_wait() -> void:
	check_now()
	while _busy:
		await get_tree().process_frame


func cancel_download() -> void:
	if phase == "downloading" or phase == "verifying":
		_cancelled_by_player = true
		client.download.cancel()
		client.stager.cancel()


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

func _on_stage_progress(_fraction: float) -> void:
	_set_download_phase("verifying")

func _set_download_phase(value: String) -> void:
	if phase != value:
		phase = value
		progress = -1.0
		state_changed.emit()

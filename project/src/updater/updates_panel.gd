class_name UpdatesPanel
extends VBoxContainer
## The Updates strip on the main screen. With the switch off it shows one line and nothing else
## runs. Plain texts only; every control is a normal focusable button in layout order.

signal restart_requested(version: String)

var client: UpdateClient
## Returns "" when it is safe to switch versions, else the reason (a game is running or pending).
var activation_blocker: Callable = Callable()
## Transcript playback suppresses automatic network access.
var startup_checks_allowed: bool = true

var _switch: CheckButton = CheckButton.new()
var _channel: OptionButton = OptionButton.new()
var _status: Label = Label.new()
var _notes: Label = Label.new()
var _check: Button = Button.new()
var _fetch: Button = Button.new()
var _install: Button = Button.new()
var _back: Button = Button.new()
var _busy: bool = false
var _startup_checked: bool = false
var _startup_notice: Label = Label.new()


func _init(update_client: UpdateClient) -> void:
	client = update_client


func _ready() -> void:
	add_child(client)
	client.status_changed.connect(_set_status)
	var row: HBoxContainer = HBoxContainer.new()
	add_child(row)
	_switch.text = "Check for updates"
	_switch.button_pressed = client.settings.enabled()
	_switch.toggled.connect(_on_switch)
	row.add_child(_switch)
	_channel.add_item("Stable")
	_channel.add_item("Preview")
	_channel.selected = 1 if client.settings.channel() == "preview" else 0
	_channel.item_selected.connect(_on_channel)
	row.add_child(_channel)
	for pair: Array in [[_check, "Check now", _on_check], [_fetch, "Download", _on_fetch],
			[_install, "Install and restart", _on_install], [_back, "Go back to the previous version", _on_back]]:
		var button: Button = pair[0]
		button.text = str(pair[1])
		var handler: Callable = pair[2]
		button.pressed.connect(handler)
		row.add_child(button)
	row.add_child(_status)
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
	_channel.visible = on
	_check.visible = on
	_fetch.visible = on and ready and not client.store.is_verified(str(client.manifest.get("version", "")))
	_install.visible = on and ready and client.store.is_verified(str(client.manifest.get("version", "")))
	_back.visible = on and not client.store.read_pointer("previous.json").is_empty()
	_channel.disabled = _busy
	_startup_notice.visible = on and not _startup_notice.text.is_empty()
	for button: Button in [_check, _fetch, _install, _back]:
		button.disabled = _busy
	if not on:
		_status.text = "Updates are off."
		_notes.text = ""


func _set_status(text: String) -> void:
	_status.text = text


func _on_switch(pressed: bool) -> void:
	client.settings.set_enabled(pressed)
	if pressed:
		_show_startup_notice()
		_run_check(true)
	else:
		client.download.cancel()
		client.candidate = {}
		client.manifest = {}
	_refresh()


func _show_startup_notice() -> void:
	if client.settings.take_startup_notice():
		_startup_notice.text = "The launcher checks GitHub for new versions at startup. Turn off 'Check for updates' above to stop these checks. Downloads and installation only start when you click their buttons."


func _on_channel(index: int) -> void:
	client.settings.set_channel("preview" if index == 1 else "stable")
	client.manifest = {}
	_refresh()


func _on_check() -> void:
	_run_check(true)


func _run_check(manual: bool) -> void:
	if _busy:
		return
	if not UpdateVersion.is_valid(client.installed_version) or client.installed_version == "0.0.0":
		_status.text = "The installed version is not known yet."
		return
	_busy = true
	_refresh()
	var result: Dictionary = await client.check(manual)
	_busy = false
	if result.get("update") == true:
		_notes.text = "%s\n%s" % [client.manifest["version"], str(client.manifest["notes"]).left(2000)]
	_refresh()


func _on_fetch() -> void:
	_busy = true
	_refresh()
	await client.fetch_and_stage()
	_busy = false
	_refresh()


func _on_install() -> void:
	var blocker: String = str(activation_blocker.call()) if activation_blocker.is_valid() else ""
	if not blocker.is_empty():
		_status.text = blocker
		return
	var result: Dictionary = client.activate()
	if result["ok"]:
		restart_requested.emit(str(result["version"]))
	_refresh()


func _on_back() -> void:
	var blocker: String = str(activation_blocker.call()) if activation_blocker.is_valid() else ""
	if not blocker.is_empty():
		_status.text = blocker
	elif client.store.rollback():
		restart_requested.emit(str(client.store.read_pointer("current.json").get("version", "")))
	else:
		_status.text = "There is no previous version to go back to."

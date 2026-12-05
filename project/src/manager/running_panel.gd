class_name RunningPanel
extends VBoxContainer
## Live instances and the native supervisor's hung-window warning.

const SMALL_FONT: int = 13

var model: ManagerModel
var summary: Label
var _elapsed: float = 0.0
var watchdog: SessionWatchdog
var force_button: Button
var warning: Label
var row: HBoxContainer
var linux_launcher: GameLauncher

func bind(state: ManagerModel, session: SessionWatchdog = null, launcher: GameLauncher = null) -> void:
	model = state
	watchdog = session
	if OS.get_name() == "Linux":
		linux_launcher = launcher
	add_child(HSeparator.new())
	row = HBoxContainer.new()
	row.name = "RunningRow"
	add_child(row)
	var heading: Label = Label.new()
	heading.text = "Running ·"
	heading.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var bold: FontVariation = FontVariation.new()
	bold.variation_embolden = 0.6
	heading.add_theme_font_override("font", bold)
	row.add_child(heading)
	summary = Label.new()
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(summary)
	force_button = Button.new()
	force_button.name = "ForceClose"
	force_button.text = "Force close"
	force_button.tooltip_text = "End this session: its game, mod manager, mods service and helpers. Unsaved progress is lost."
	force_button.add_theme_font_size_override("font_size", SMALL_FONT)
	row.add_child(force_button)
	warning = Label.new()
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(warning)
	force_button.pressed.connect(_force_close)
	model.changed.connect(render)
	render()

func _process(delta: float) -> void:
	if model == null or ((model.instances == null or model.instances.rows.is_empty()) and (watchdog == null or not watchdog.configured()) and linux_launcher == null):
		_elapsed = 0.0
		return
	_elapsed += delta
	if _elapsed >= 1.0:
		_elapsed = fmod(_elapsed, 1.0)
		render()

func render() -> void:
	if watchdog != null:
		if linux_launcher != null and linux_launcher.direct_pid == 0:
			watchdog.closing = false
		watchdog.poll()
	var hung: bool = watchdog != null and (watchdog.hung or watchdog.closing)
	force_button.visible = true
	force_button.disabled = not hung or watchdog.closing
	if linux_launcher != null and linux_launcher.direct_pid > 0:
		force_button.tooltip_text = "End the game started by this launcher and its helpers. Unsaved progress is lost."
	warning.text = "Closing this session..." if watchdog != null and watchdog.closing else "A game window is not responding. Force close ends this session and its helpers."
	warning.visible = hung
	if model.instances == null or model.instances.rows.is_empty():
		summary.text = "Game running." if linux_launcher != null and linux_launcher.direct_pid > 0 else "No games running."
		return
	var lines: PackedStringArray = []
	for row: Dictionary in model.instances.rows:
		var profile: String = str(row["profile"])
		for item: Dictionary in model.profiles:
			if str(item.get("id", "")) == profile:
				profile = str(item.get("name", profile))
				break
		var seconds: int = maxi(0, int(Time.get_unix_time_from_system() - float(str(row["started"]))))
		lines.append("#%s  %s  PID %s  %02d:%02d:%02d%s" % [row["id"], profile, row["pid"], seconds / 3600, (seconds / 60) % 60, seconds % 60, "" if row.get("verified", false) == true else " (not verified)"])
	summary.text = "\n".join(lines)


func _force_close() -> void:
	if linux_launcher != null and linux_launcher.direct_pid > 0:
		if watchdog == null or not watchdog.hung or watchdog.closing:
			return
		if linux_launcher.request_direct_game_close():
			watchdog.closing = true
		else:
			model.show_error("Could not request the game to close.")
		render()
		return
	if watchdog != null and not watchdog.force_close():
		model.show_error(watchdog.error_message)
	render()

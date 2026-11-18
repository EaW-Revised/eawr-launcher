class_name RunningPanel
extends VBoxContainer
## Live instances and the native supervisor's hung-window warning.

var model: ManagerModel
var summary: Label
var _elapsed: float = 0.0
var watchdog: SessionWatchdog
var force_button: Button
var warning: Label

func bind(state: ManagerModel, session: SessionWatchdog = null) -> void:
	model = state
	watchdog = session
	var heading: Label = Label.new()
	heading.text = "Running"
	add_child(heading)
	summary = Label.new()
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(summary)
	warning = Label.new()
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(warning)
	force_button = Button.new()
	force_button.name = "ForceClose"
	force_button.text = "Force close"
	force_button.tooltip_text = "End this session: its game, mod manager, mods service and helpers. Unsaved progress is lost."
	add_child(force_button)
	force_button.pressed.connect(_force_close)
	model.changed.connect(render)
	render()

func _process(delta: float) -> void:
	if model == null or ((model.instances == null or model.instances.rows.is_empty()) and (watchdog == null or not watchdog.configured())):
		_elapsed = 0.0
		return
	_elapsed += delta
	if _elapsed >= 1.0:
		_elapsed = fmod(_elapsed, 1.0)
		render()

func render() -> void:
	if watchdog != null:
		watchdog.poll()
	force_button.visible = watchdog != null and (watchdog.hung or watchdog.closing)
	force_button.disabled = watchdog != null and watchdog.closing
	warning.text = "Closing this session..." if watchdog != null and watchdog.closing else "A game window is not responding. Force close ends this session and its helpers."
	warning.visible = force_button.visible
	if model.instances == null or model.instances.rows.is_empty():
		summary.text = "No games running."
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
	if watchdog != null and not watchdog.force_close():
		model.show_error(watchdog.error_message)
	render()

class_name RunningPanel
extends VBoxContainer
## Live instances are read-only here; close a game in its own window.

var model: ManagerModel
var summary: Label
var _elapsed: float = 0.0

func bind(state: ManagerModel) -> void:
	model = state
	var heading: Label = Label.new()
	heading.text = "Running"
	add_child(heading)
	summary = Label.new()
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(summary)
	model.changed.connect(render)
	render()

func _process(delta: float) -> void:
	if model == null or model.instances == null or model.instances.rows.is_empty():
		_elapsed = 0.0
		return
	_elapsed += delta
	if _elapsed >= 1.0:
		_elapsed = fmod(_elapsed, 1.0)
		render()

func render() -> void:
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

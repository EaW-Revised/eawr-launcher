class_name PlayCheckDialog
extends ConfirmationDialog
## Simple mode has no Load check tab (game#10294), so a check that holds up Play shows here: its progress with Skip
## and Cancel, or why Play stopped. The "Play anyway?" question stays LoadCheckView's.

const EXAMPLES: int = 3

var model: ManagerModel
var _waiting: bool = false


func bind(state: ManagerModel) -> void:
	model = state
	dialog_autowrap = true
	min_size = Vector2i(480, 140)
	cancel_button_text = "Cancel"
	confirmed.connect(func() -> void:
		if _waiting:
			_waiting = false
			model.load_check.skip_play())
	canceled.connect(func() -> void:
		if _waiting:
			_waiting = false
			model.load_check.cancel())
	model.load_check.changed.connect(refresh)
	model.load_check.progress.connect(refresh)
	model.load_check.confirmation_requested.connect(_close)
	model.load_check.play_stopped.connect(_stopped)


## Only a real run is shown: reading a cached result is over before anybody could read a dialog.
func refresh() -> void:
	var check: LoadCheckModel = model.load_check
	var running: bool = check.can_skip_play() and check.note != "checking the current load order"
	if not running or AdvancedMode.on(model):
		if _waiting:
			_close()
		return
	title = "Checking mods before playing"
	dialog_text = check.status()
	ok_button_text = "Skip and Play"
	get_cancel_button().visible = true
	if not _waiting:
		_waiting = true
		popup_centered()


## The first diagnostics of a report, to put under the question in simple mode.
static func findings(groups: Array[Dictionary]) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for group: Dictionary in groups.slice(0, EXAMPLES):
		lines.append("%s (%s) - %s" % [group.get("code", ""), int(str(group.get("count", 0))), group.get("severity", "")])
		var examples: Variant = group.get("examples", [])
		if examples is Array:
			var entries: Array = examples
			if not entries.is_empty():
				lines.append("  " + str(entries[0]))
	return "" if lines.is_empty() else "\n\n" + "\n".join(lines)


func _stopped(reason: String) -> void:
	if AdvancedMode.on(model):
		return
	_waiting = false
	title = "Play did not start"
	dialog_text = reason
	ok_button_text = "Close"
	get_cancel_button().visible = false
	popup_centered()


func _close() -> void:
	_waiting = false
	hide()

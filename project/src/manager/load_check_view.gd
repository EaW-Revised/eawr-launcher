class_name LoadCheckView
extends VBoxContainer
## Focusable controls and copyable report text; all rows are service-owned.

var model: ManagerModel
var check_model: LoadCheckModel
var draft_dirty: bool = false

@onready var _status: Label = %LoadCheckStatus
@onready var _run: Button = %RunLoadCheck
@onready var _cancel: Button = %CancelLoadCheck
@onready var _skip: Button = %SkipLoadCheck
@onready var _details: Button = %LoadCheckDetails
@onready var _dialog: AcceptDialog = %LoadCheckDialog
@onready var _text: TextEdit = %LoadCheckText
@onready var _code: LineEdit = %ContentCode
@onready var _timer: Timer = %WarningTimer
@onready var _notes: VBoxContainer = %LoadNotes
@onready var _notes_banner: Label = %LoadNotesBanner
@onready var _notes_text: TextEdit = %LoadNotesText
@onready var _confirm: ConfirmationDialog = %LoadCheckPlayDialog


func bind(state: ManagerModel) -> void:
	model = state
	check_model = model.load_check
	_run.pressed.connect(check_model.run)
	_cancel.pressed.connect(check_model.cancel)
	_skip.pressed.connect(check_model.skip_play)
	_details.pressed.connect(func() -> void:
		_dialog.popup_centered()
		_text.grab_focus())
	check_model.confirmation_requested.connect(func() -> void:
		_confirm.dialog_text = check_model.play_question
		_confirm.popup_centered()
		_confirm.get_cancel_button().grab_focus())
	check_model.warnings_ready.connect(func() -> void: _timer.start())
	_timer.timeout.connect(check_model.continue_after_warnings)
	_confirm.confirmed.connect(check_model.confirm_play)
	_confirm.canceled.connect(check_model.decline_play)
	model.changed.connect(render)
	check_model.progress.connect(func() -> void: _status.text = check_model.status())
	render()


func render() -> void:
	if model == null or not is_inside_tree():
		return
	if not model.download_note().is_empty() and _confirm.visible:
		_confirm.hide()
		check_model.decline_play()
	var focused: Control = get_viewport().gui_get_focus_owner()
	visible = check_model.available()
	_status.text = check_model.status()
	_render_notes()
	_run.disabled = model.busy or model.selected.is_empty() or draft_dirty
	_cancel.disabled = not check_model.active
	_skip.disabled = not check_model.can_skip_play()
	if focused == _run and check_model.active:
		_cancel.grab_focus()
	elif focused == _cancel and not check_model.active and not _run.disabled:
		_run.grab_focus()
	_details.disabled = check_model.report.is_empty() and check_model.groups.is_empty()
	_code.text = str(check_model.report.get("content_code", ""))
	var lines: PackedStringArray = PackedStringArray()
	lines.append("Stage reached: " + check_model.stage)
	var duration: String = check_model.duration_text()
	if not duration.is_empty():
		lines.append("Run time: " + duration)
	lines.append("Space skirmish content code: for this game version. Multiplayer handshake remains authoritative.")
	lines.append("Requirement checks:")
	for requirement: Dictionary in ManagerState.rows(check_model.report.get("requirements")):
		lines.append("  needs %s %s: %s" % ["FoC" if requirement.get("kind") == "foc" else "parent", model.label_for_key(str(requirement.get("key", ""))),
			"satisfied" if requirement.get("satisfied", false) == true else "not satisfied"])
	for group: Dictionary in check_model.groups:
		lines.append("%s (%s) - %s" % [group.get("code", ""), int(str(group.get("count", 0))), group.get("severity", "")])
		var examples: Variant = group.get("examples", [])
		if examples is Array:
			var entries: Array = examples
			for index: int in mini(3, entries.size()):
				lines.append("  " + str(entries[index]))
	var text: String = "\n".join(lines)
	if _text.text != text:
		_text.text = text


func _render_notes() -> void:
	var notes: LoadNotesModel = check_model.load_notes
	_notes.visible = notes.available() and (not notes.report.is_empty() or not notes.banner.is_empty())
	_notes_banner.text = notes.banner if not notes.banner.is_empty() else notes.verification
	_notes_banner.visible = not _notes_banner.text.is_empty()
	_notes_text.visible = not notes.report.is_empty()
	var lines: PackedStringArray = PackedStringArray()
	if notes.report.get("truncated", false) == true:
		lines.append("Some notes or fields were truncated.")
	for group: Dictionary in ManagerState.rows(notes.report.get("groups")):
		var layer: Dictionary = ManagerState.object(group.get("layer"))
		lines.append("%s — %s%s" % [str(layer.get("mod_id", "Stock")), str(group.get("file", "")),
			" (truncated)" if group.get("truncated", false) == true else ""])
		for row: Dictionary in ManagerState.rows(group.get("notes")):
			lines.append("  %s [%s] %s: %s" % [row.get("code", ""), row.get("class", ""),
				row.get("action", ""), row.get("message", "")])
			lines.append("    %s / %s, line %s | authored: %s | effective: %s | retail: %s | phase: %s" % [
				row.get("object", ""), row.get("tag", ""), row.get("line", ""), row.get("authored_value", ""),
				row.get("effective_value", ""), row.get("retail", ""), row.get("phase", "")])
	_notes_text.text = "\n".join(lines)

class_name LoadNotesModel
extends RefCounted
## Presents the last notes written by the game; no engine diagnostics are recomputed.

signal changed()

## A profile on a big chain can carry thousands of notes. A wrapped text box lays out every line it holds, so
## showing them all froze the window for seconds (the native watchdog then called it not responding). The panel
## shows the first notes and says how many more exist.
const MAX_SHOWN_NOTES: int = 300

var client: ModsServiceClient
var profile_id: String = ""
var report: Dictionary = {}
var banner: String = ""
var verification: String = ""
## Notes in the report, and how many of them display_text() lists (the rest are summarised in one line).
var total_notes: int = 0
var shown_notes: int = 0
## Counts every change of what the panel shows, so a view can skip work when nothing changed.
var revision: int = 0
var _request: int = -1
var _text: String = ""
var _text_revision: int = -1


func _init(service: ModsServiceClient) -> void:
	client = service
	client.response_received.connect(_response)
	client.request_failed.connect(_failed)


func available() -> bool:
	return client.has_capability("loadnotes.read")


func select_profile(id: String) -> void:
	profile_id = id
	report = {}
	banner = ""
	verification = ""
	_request = -1
	if available() and not id.is_empty():
		_request = client.read_load_notes(id)
		if _request < 0:
			banner = "Load notes: service unavailable"
	_touch()
	changed.emit()


func _response(id: int, method: String, result: Dictionary) -> void:
	if id != _request or method != "loadnotes.read":
		return
	_request = -1
	report = ManagerState.object(result.get("report"))
	if not report.is_empty():
		var current: String = str(result.get("current_chain_fingerprint", ""))
		var written: String = str(report.get("chain_fingerprint", ""))
		if current.is_empty() or written.is_empty():
			verification = "Unverified notes: chain identity is unavailable."
		elif current != written:
			verification = "Notes are from a different chain and may be out of date."
	_touch()
	changed.emit()


func _failed(id: int, method: String, code: String, message: String, _data: Dictionary) -> void:
	if id != _request or method != "loadnotes.read":
		return
	_request = -1
	banner = "Load notes: %s: %s" % [code, message]
	_touch()
	changed.emit()


## The notes as text for the panel: built once per change, at most MAX_SHOWN_NOTES notes.
func display_text() -> String:
	if _text_revision != revision:
		_text = _build_text()
		_text_revision = revision
	return _text


func _touch() -> void:
	revision += 1


func _build_text() -> String:
	total_notes = 0
	shown_notes = 0
	var lines: PackedStringArray = PackedStringArray()
	if report.get("truncated", false) == true:
		lines.append("Some notes or fields were truncated.")
	var groups: Array[Dictionary] = ManagerState.rows(report.get("groups"))
	for group: Dictionary in groups:
		total_notes += ManagerState.rows(group.get("notes")).size()
	for group: Dictionary in groups:
		if shown_notes >= MAX_SHOWN_NOTES:
			break
		var layer: Dictionary = ManagerState.object(group.get("layer"))
		lines.append("%s — %s%s" % [str(layer.get("mod_id", "Stock")), str(group.get("file", "")),
			" (truncated)" if group.get("truncated", false) == true else ""])
		for row: Dictionary in ManagerState.rows(group.get("notes")):
			if shown_notes >= MAX_SHOWN_NOTES:
				break
			shown_notes += 1
			lines.append("  %s [%s] %s: %s" % [row.get("code", ""), row.get("class", ""),
				row.get("action", ""), row.get("message", "")])
			lines.append("    %s / %s, line %s | authored: %s | effective: %s | retail: %s | phase: %s" % [
				row.get("object", ""), row.get("tag", ""), row.get("line", ""), row.get("authored_value", ""),
				row.get("effective_value", ""), row.get("retail", ""), row.get("phase", "")])
	if total_notes > shown_notes:
		lines.append("")
		lines.append("Showing the first %d of %d notes." % [shown_notes, total_notes])
	return "\n".join(lines)

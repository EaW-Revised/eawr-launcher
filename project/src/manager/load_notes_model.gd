class_name LoadNotesModel
extends RefCounted
## Presents the last notes written by the game; no engine diagnostics are recomputed.

signal changed()

## A profile on a big chain can carry thousands of notes. A wrapped text box lays out every line it holds, so
## showing them all froze the window for seconds (the native watchdog then called it not responding). The panel
## shows the most severe notes (class A first, then B, then C) and says how many more exist. The cap holds for class A
## too: a chain with thousands of refused notes froze the window the same way.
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
			verification = "Unverified notes: the load order they were written for is unknown."
		elif current != written:
			verification = "Notes were written for a different load order and may be out of date."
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
	# Every note with its group, so the severity order can cut across groups.
	var entries: Array[Dictionary] = []
	var counts: Array[int] = [0, 0, 0]
	for group: Dictionary in ManagerState.rows(report.get("groups")):
		var layer: Dictionary = ManagerState.object(group.get("layer"))
		var place: String = "%s — %s%s" % [str(layer.get("mod_id", "Stock")), str(group.get("file", "")),
			" (truncated)" if group.get("truncated", false) == true else ""]
		for row: Dictionary in ManagerState.rows(group.get("notes")):
			var rank: int = _rank(str(row.get("class", "")))
			if rank < counts.size():
				counts[rank] += 1
			entries.append({"rank": rank, "place": place, "row": row})
	total_notes = entries.size()
	# Class A first, then B, then C (stable inside a class), at most MAX_SHOWN_NOTES of them.
	var ordered: Array[Dictionary] = []
	for rank: int in 4:
		for entry: Dictionary in entries:
			if entry["rank"] == rank:
				ordered.append(entry)
	var limit: int = MAX_SHOWN_NOTES
	var last_place: String = ""
	for entry: Dictionary in ordered:
		if shown_notes >= limit:
			break
		shown_notes += 1
		var row: Dictionary = entry["row"]
		if entry["place"] != last_place:
			last_place = entry["place"]
			lines.append(last_place)
		lines.append("  %s [%s] %s: %s" % [row.get("code", ""), row.get("class", ""),
			row.get("action", ""), row.get("message", "")])
		lines.append("    %s / %s, line %s | authored: %s | effective: %s | retail: %s | phase: %s" % [
			row.get("object", ""), row.get("tag", ""), row.get("line", ""), row.get("authored_value", ""),
			row.get("effective_value", ""), row.get("retail", ""), row.get("phase", "")])
	if total_notes > shown_notes:
		var hidden: int = total_notes - shown_notes
		lines.append("+%d more %s" % [hidden, "note" if hidden == 1 else "notes"])
		lines.append("")
		lines.append("A: %d, B: %d, C: %d; showing first %d of %d notes (most severe first)." % [
			counts[0], counts[1], counts[2], shown_notes, total_notes])
	return "\n".join(lines)


static func _rank(note_class: String) -> int:
	match note_class:
		"A":
			return 0
		"B":
			return 1
		"C":
			return 2
	return 3

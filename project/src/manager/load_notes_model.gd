class_name LoadNotesModel
extends RefCounted
## Presents the last notes written by the game; no engine diagnostics are recomputed.

signal changed()

var client: ModsServiceClient
var profile_id: String = ""
var report: Dictionary = {}
var banner: String = ""
var verification: String = ""
var _request: int = -1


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
	changed.emit()


func _failed(id: int, method: String, code: String, message: String, _data: Dictionary) -> void:
	if id != _request or method != "loadnotes.read":
		return
	_request = -1
	banner = "Load notes: %s: %s" % [code, message]
	changed.emit()

class_name GameFilesModel
extends RefCounted
## What the service says about the game's files for the selected profile. The launcher compares no game files itself.

signal changed()

const METHOD: String = "gamedata.report"
const LIST_LIMIT: int = 500
const BUSY: String = "EAWR-MODS-SVC-0010"

var client: ModsServiceClient
var report: Dictionary = {}
var pending: bool = false
var _signature: String = ""
var _request: int = -1


func _init(service: ModsServiceClient) -> void:
	client = service
	client.response_received.connect(_response)
	client.request_failed.connect(_failed)


## A service that knows launch.game_data also has the report. Without it nothing is shown and nothing is sent.
func available() -> bool:
	return client.state == ModsServiceClient.State.READY and client.has_capability(METHOD)


## Asks once per saved profile content. Only a profile that plays with the shared files has something to report.
func sync(profile: Dictionary, blocked: bool) -> void:
	if blocked or not available():
		return
	var id: String = str(profile.get("id", ""))
	var launch: Dictionary = ManagerState.object(profile.get("launch"))
	var wanted: bool = not id.is_empty() and LaunchFlags.game_data(launch) == LaunchFlags.SHARED
	var signature: String = id + JSON.stringify(profile.get("layers", [])) if wanted else ""
	if signature == _signature:
		return
	_signature = signature
	report = {}
	_request = client.request(METHOD, {"profile": id, "limit": LIST_LIMIT}) if wanted else -1
	pending = _request >= 0


func _response(id: int, method: String, result: Dictionary) -> void:
	if id != _request or method != METHOD:
		return
	_finish(result)


func _failed(id: int, method: String, code: String, _message: String, _data: Dictionary) -> void:
	if id != _request or method != METHOD:
		return
	if code == BUSY:
		_signature = "" # the records view runs one request at a time: the next refresh asks again
	_finish({})


func _finish(result: Dictionary) -> void:
	_request = -1
	pending = false
	report = result
	changed.emit()


## True when the service had both versions of the maps, so its counts mean something.
func known() -> bool:
	return report.get("known") == true


func count(key: String) -> int:
	var value: Variant = ManagerState.object(report.get("older")).get(key)
	return int(str(value)) if value is int or value is float else 0


## The older maps one per line, then how many more there are.
func list_text() -> String:
	var lines: PackedStringArray = PackedStringArray()
	for row: Dictionary in ManagerState.rows(report.get("rows")):
		lines.append(str(row.get("path", "")))
	var total: Variant = report.get("total")
	var more: int = (int(str(total)) if total is int or total is float else 0) - lines.size()
	if more > 0:
		lines.append("and %d more" % more)
	return "\n".join(lines)

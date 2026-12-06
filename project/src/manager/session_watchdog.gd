class_name SessionWatchdog
extends RefCounted
## Native supervisor IPC. No synchronous process waits or window messages on the manager thread.

var path: String = ""
var token: String = ""
var hung: bool = false
var closing: bool = false
var error_message: String = ""
var _heartbeat_sequence: int = 0


func _init(options: Dictionary = {}) -> void:
	path = str(options.get("--eawr-watchdog", ""))
	token = str(options.get("--eawr-watchdog-token", ""))


func configured() -> bool:
	return not path.is_empty() and not token.is_empty()


## The Linux supervisor samples progress on the manager's main loop.
func heartbeat() -> bool:
	if not configured():
		return false
	_heartbeat_sequence += 1
	return UpdateJsonFile.write(path.get_base_dir().path_join("heartbeat.json"),
		{"version": 1, "token": token, "sequence": _heartbeat_sequence})


func poll() -> void:
	hung = false
	if not configured():
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var text: String = file.get_buffer(4097).get_string_from_utf8()
	file.close()
	if text.length() > 4096:
		return
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		return
	var data: Variant = json.data
	if not data is Dictionary:
		return
	var status: Dictionary = {}
	for key: Variant in data:
		status[key] = data[key]
	accept_status(status)


## Linux supervisor #9568 supplies the same authenticated status document as Windows.
func accept_status(status: Dictionary) -> void:
	hung = false
	if not configured():
		return
	var version: Variant = status.get("version")
	# The native supervisor raises "prompt" only for a hang that lasts; "hung" alone is a short stall that
	# usually recovers. An older supervisor sends no "prompt", and then "hung" is all there is.
	var warning: Variant = status.get("prompt", status.get("hung"))
	hung = (version is float or version is int) and version == 1 and str(status.get("token", "")) == token and warning is bool and warning == true


func force_close() -> bool:
	if not configured():
		return false
	var request: String = path.get_base_dir().path_join("force-close.json")
	if not UpdateJsonFile.write(request, {"action": "force-close", "token": token}):
		error_message = "Could not request Force close. End the EAWR process in Task Manager."
		return false
	closing = true
	return true

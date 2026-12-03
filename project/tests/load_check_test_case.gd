class_name LoadCheckTestCase
extends TestCase
## Shared scripted-transport helpers for the load check tests.

class ControlledTransport extends ServiceTransport:
	var sent: Array[Dictionary] = []
	var replies: PackedStringArray = PackedStringArray()
	var opened: bool = false

	func open() -> bool:
		opened = true
		return true

	func send_line(line: String) -> bool:
		var message: Dictionary = ManagerState.object(JSON.parse_string(line))
		sent.append(message)
		return true

	func read_lines() -> PackedStringArray:
		var result: PackedStringArray = replies
		replies = PackedStringArray()
		return result

	func is_open() -> bool:
		return opened

	func close() -> void:
		opened = false

var transport: ControlledTransport = ControlledTransport.new()
var client: ModsServiceClient = ModsServiceClient.new(1)
var gate: LoadCheckModel


func _open(capable: bool = true) -> void:
	check(client.start(transport), "transport starts")
	_answer(1, {"protocol": {"major": 1, "minor": 3 if capable else 2},
		"service_version": "0.0.0", "engine_build": "0.0.0+test", "game_release": "0.0.0",
		"capabilities": ["loadcheck.start", "loadcheck.result", "loadcheck.cancel", "profile.save", "profile.list", "profile.delete"] if capable else ["profile.save"]})
	gate = LoadCheckModel.new(client)


func _answer(id: int, result: Dictionary) -> void:
	transport.replies.append(JSON.stringify({"id": id, "result": result}))
	client.poll()


func _latest_id() -> int:
	return int(str(transport.sent.back()["id"]))


func _cached(report: Variant, cursor: Variant = null) -> void:
	_answer(_latest_id(), {"report": report, "next_cursor": cursor})


func _report(errors: int = 0, warnings: int = 0) -> Dictionary:
	return {"scope": "space-skirmish", "stage": "units" if errors > 0 else "identity",
		"ok": errors == 0, "error_count": errors, "warning_count": warnings,
		"content_code": "ABCDEFGHIJ", "requirements": [{"kind": "foc", "key": "", "satisfied": true}],
		"diagnostics": [{"code": "SYNTHETIC-CODE", "severity": "error" if errors > 0 else "warning",
			"count": 12, "examples": ["one", "two", "three", "four"]}]}

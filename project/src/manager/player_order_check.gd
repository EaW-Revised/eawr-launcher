class_name PlayerOrderCheck
extends RefCounted
## Draft protocol 1.2 presentation adapter. Dependency decisions belong to chain.check.

var unchecked: bool = false
var warnings: Array[Dictionary] = []
var note: String = ""
var _accepted: PackedStringArray = PackedStringArray()
var _layers: Array[Dictionary] = []


func reset() -> void:
	warnings.clear()
	_accepted.clear()
	note = ""


func params(profile: Dictionary) -> Dictionary:
	var layers: Array[Dictionary] = []
	for layer: Dictionary in ManagerModel.rows(profile.get("layers")):
		layers.append({"key": str(layer.get("key", ""))})
	if layers != _layers:
		_accepted.clear()
		warnings.clear()
	_layers = layers.duplicate(true)
	return {"layers": layers, "accepted_warnings": Array(_accepted)}


func read(result: Dictionary) -> void:
	warnings = ManagerModel.rows(result.get("warnings"))
	var messages: PackedStringArray = PackedStringArray()
	for warning: Dictionary in warnings:
		messages.append("%s %s: %s" % [warning.get("code", ""), warning.get("key", ""), warning.get("message", "")])
	if result.get("launchable", false) != true and messages.is_empty():
		messages.append("The service did not approve this order.")
	note = "\n".join(messages)


func can_accept() -> bool:
	for warning: Dictionary in warnings:
		if not _accepted.has(str(warning.get("code", ""))):
			return true
	return false


func accept() -> void:
	for warning: Dictionary in warnings:
		var code: String = str(warning.get("code", ""))
		if not code.is_empty() and not _accepted.has(code):
			_accepted.append(code)

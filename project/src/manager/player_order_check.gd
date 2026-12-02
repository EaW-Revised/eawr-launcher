class_name PlayerOrderCheck
extends RefCounted
## Service protocol 1.2 presentation adapter. Dependency decisions belong to chain.check.

var unchecked: bool = false
## Optional key -> "Name (key)" formatter supplied by the model.
var labeler: Callable = Callable()
var scrubber: Callable = Callable()
var diagnostics: Array[Dictionary] = []
var warnings: Array[Dictionary] = []
var note: String = ""
var _accepted: PackedStringArray = PackedStringArray()
var _layers: Array[Dictionary] = []


func reset() -> void:
	diagnostics.clear()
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
	diagnostics = ManagerModel.rows(result.get("diagnostics"))
	warnings = ManagerModel.rows(result.get("warnings"))
	var messages: PackedStringArray = PackedStringArray()
	for warning: Dictionary in diagnostics + warnings:
		var message: String = str(warning.get("message", ""))
		if scrubber.is_valid():
			message = scrubber.call(message)
		messages.append("%s: %s" % [_label(str(warning.get("key", ""))), message])
	if result.get("launchable", false) != true and messages.is_empty():
		messages.append("The service did not approve this order.")
	note = "\n".join(messages)


func can_accept() -> bool:
	if not diagnostics.is_empty():
		return false
	for warning: Dictionary in warnings:
		if not _accepted.has(str(warning.get("code", ""))):
			return true
	return false


func accept() -> void:
	if not can_accept():
		return
	for warning: Dictionary in warnings:
		var code: String = str(warning.get("code", ""))
		if not code.is_empty() and not _accepted.has(code):
			_accepted.append(code)


func _label(key: String) -> String:
	if labeler.is_valid():
		var text: String = labeler.call(key)
		return text
	return key

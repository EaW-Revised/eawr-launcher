class_name OrderTestCase
extends ManagerTestCase
## Profile presentation fixtures and recorded protocol 1.2 check responses.


func _player_profile() -> Dictionary:
	var profile: Dictionary = _profile()
	var layers: Array[Dictionary] = ManagerModel.rows(_result(4)["layers"])
	layers.reverse()
	profile["layers"] = layers
	profile["order_source"] = "player"
	profile["separators"] = [{"before": 0, "label": "My group"}]
	return profile


func _draft_profile(profile: Dictionary) -> void:
	_draft_responses[5] = {"id": 5, "result": {"profile": profile}}
	var loaded: Dictionary = _response(7)
	ManagerModel.object(loaded["result"])["profile"] = profile
	_draft_responses[7] = loaded


func _chain_bootstrap() -> Array[Dictionary]:
	# Initial chain profile remains the unchanged 1.1 response even when edited save/load is a draft.
	_draft_responses[30] = {"id": 30, "result": _result(7).duplicate(true)}
	var initial: Dictionary = _profile()
	initial["order_source"] = "chain"
	initial["layers"] = [ManagerModel.rows(_result(4)["layers"])[0]]
	initial["separators"] = []
	ManagerModel.object(_draft_responses[30]["result"])["profile"] = initial
	var boot: Array[Dictionary] = []
	_discovery(boot)
	_add(boot, "profile.list", {}, 6)
	_add(boot, "profile.load", {"id": "fixture"}, 30)
	_add(boot, "chain.resolve", _resolve_params(), 4)
	return boot


func _enable_check() -> void:
	_draft_responses.erase(1)


func _disable_check() -> void:
	var hello: Dictionary = _response(1)
	var result: Dictionary = ManagerModel.object(hello["result"])
	var capabilities: Array = result["capabilities"]
	capabilities.erase("chain.check")
	result["protocol"] = {"major": 1, "minor": 1}
	_draft_responses[1] = hello


func _check_result(case_name: String) -> Dictionary:
	var text: String = FileAccess.get_file_as_string("res://tests/transcripts/chain_check_%s.jsonl" % case_name)
	for line: String in text.split("\n", false):
		var entry: Dictionary = ManagerModel.object(JSON.parse_string(line))
		var message: Dictionary = ManagerModel.object(entry.get("msg"))
		if entry.get("dir") == "s2c" and message.get("id") == 4:
			return ManagerModel.object(message.get("result"))
	return {}


func _check_response(id: int, case_name: String) -> void:
	_draft_responses[id] = {"id": id, "result": _check_result(case_name)}

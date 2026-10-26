class_name OrderTestCase
extends ManagerTestCase
## Draft profile and optional 1.2 check fixtures over unchanged 1.1 discovery rows.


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
	_draft_protocol = "1.2"
	var hello: Dictionary = _response(1)
	var result: Dictionary = ManagerModel.object(hello["result"])
	result["capabilities"] = ["chain.check", "chain.resolve", "game.find", "hello", "mods.discover", "profile.delete", "profile.list", "profile.load", "profile.save", "shutdown"]
	result["protocol"] = {"major": 1, "minor": 2}
	_draft_responses[1] = hello

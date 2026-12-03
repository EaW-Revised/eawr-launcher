class_name WorkshopWatchTestCase
extends LoadCheckTestCase
## Controlled protocol 1.5 replies; synthetic Steam transitions, no live network or file parsing in Godot.

var manager: ManagerModel
var watch: WorkshopWatchModel


func _open_watch(minor: int = 5, capable: bool = true) -> void:
	manager = ManagerModel.new(client)
	gate = manager.load_check
	watch = manager.workshop_watch
	check(client.start(transport), "fake service starts")
	var capabilities: Array[String] = ["mods.discover", "profile.list", "profile.load", "chain.check", "chain.resolve", "profile.save"]
	if capable:
		capabilities.append("mods.changes")
	_answer(1, {"protocol": {"major": 1, "minor": minor}, "service_version": "0.0.0",
		"engine_build": "synthetic", "game_release": "0.0.0", "capabilities": capabilities})
	manager.loaded = true
	manager.discovery_complete = true
	manager.game = {"root": "synthetic-game"}
	manager.selected = {"id": "fixture", "name": "fixture", "order_source": "player",
		"layers": [{"key": "workshop:77", "root": "synthetic-77"}, {"key": "workshop:88", "root": "synthetic-88"}]}
	manager.selected_status = "ok"
	manager.selected_launchable = true
	manager.records = [_record("workshop:77"), _record("workshop:88")]
	manager.layer_rows = manager.records.duplicate(true)


static func _record(key: String, state: String = "installed") -> Dictionary:
	return {"key": key, "name": key, "kind": "workshop", "root": "synthetic-item", "state": state,
		"role": "playable", "fingerprint": {"time_updated": 1000}}


func _baseline() -> void:
	watch.tick(0.0, true)
	_answer(_latest_id(), {"revision": "a".repeat(64), "changed": false, "complete": true})


func _change(revision: String = "b") -> void:
	watch.tick(3.0, true)
	_answer(_latest_id(), {"revision": revision.repeat(64), "changed": true, "complete": true})


func _discovered(state: String = "installed") -> void:
	var startup: bool = transport.sent.back()["method"] == "mods.startup"
	_answer(_latest_id(), {"records": [_record("workshop:77", state), _record("workshop:88"), _record("workshop:99")],
		"warnings": [], "next_cursor": null})
	if startup:
		_answer(_latest_id(), {"profiles": [{"id": "fixture", "name": "fixture", "status": "ok"}], "next_cursor": null})
	_answer(_latest_id(), {"profile": manager.selected.duplicate(true), "status": "missing" if state == "downloading" else "ok",
		"rows": [_record("workshop:77", state), _record("workshop:88")]})
	check(manager.busy and not manager.can_request_play(), "Play waits for saved-chain revalidation")
	_answer(_latest_id(), {"launchable": state != "downloading", "diagnostics": [], "edges": [], "rows": []})


func _finish_watch() -> void:
	check_equal(client.pending_count(), 0, "owned requests finished")
	client.shutdown()

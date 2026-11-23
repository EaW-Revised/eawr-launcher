class_name FakeProfileService
extends ServiceTransport
## In-memory stand-in for the service that, unlike a transcript, stores profiles by id like the real one.
## chain.resolve answers the one-layer chain of the leaf it is asked about.

var store: Dictionary = {}
var _open: bool = false
var _outbox: PackedStringArray = PackedStringArray()


func add_profile(id: String, name: String, keys: Array[String]) -> void:
	store[id] = _profile(id, name, keys)


static func layer(key: String) -> Dictionary:
	return {"key": key, "root": "<fixture>/Mods/" + key.trim_prefix("mods:")}


static func _profile(id: String, name: String, keys: Array[String]) -> Dictionary:
	var layers: Array = []
	for key: String in keys:
		layers.append(layer(key))
	return {"format": "eawr-mod-profile", "version": 1, "id": id, "name": name, "layers": layers,
		"order_source": "chain", "separators": [],
		"launch": {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": null},
		"accepted": {"chain_fingerprint": "", "load_check": ""}}


func open() -> bool:
	_open = true
	return true


func is_open() -> bool:
	return _open


func close() -> void:
	_open = false


func read_lines() -> PackedStringArray:
	var lines: PackedStringArray = _outbox
	_outbox = PackedStringArray()
	return lines


func send_line(line: String) -> bool:
	var request: Dictionary = ManagerModel.object(JSON.parse_string(line))
	var params: Dictionary = ManagerModel.object(request.get("params"))
	var result: Dictionary = _answer(str(request.get("method")), params)
	_outbox.append(JSON.stringify({"id": request.get("id"), "result": result}))
	return true


func _answer(method: String, params: Dictionary) -> Dictionary:
	match method:
		"hello":
			return {"protocol": {"major": 1, "minor": 2}, "service_version": "0.0.0", "engine_build": "0.0.0+fake", "game_release": "0.0.0",
				"capabilities": ["chain.resolve", "game.find", "hello", "mods.discover", "profile.delete", "profile.list", "profile.load", "profile.save", "shutdown"]}
		"game.find":
			return {"root": "<fixture>/game", "kind": "other", "diagnostics": []}
		"mods.discover":
			var records: Array = []
			for key: String in ["mods:A1", "mods:B1", "mods:C1"]:
				records.append({"key": key, "kind": "mods-folder", "name": key.trim_prefix("mods:"), "alias": null, "root": str(layer(key)["root"]),
					"has_data": true, "metadata": {"launch_script_hints": []}, "role": "unknown", "state": "installed",
					"fingerprint": {"acf_manifest": "", "time_updated": 0, "acf_size": 0, "tree": "", "tree_files": 0, "tree_capped": false}, "warnings": []})
			return {"records": records, "next_cursor": null, "warnings": []}
		"profile.list":
			var listed: Array = []
			var ids: Array = store.keys()
			ids.sort()
			for id: String in ids:
				listed.append({"id": id, "name": store[id]["name"], "status": "ok"})
			return {"profiles": listed, "next_cursor": null}
		"profile.load":
			var profile: Dictionary = ManagerModel.object(store.get(str(params.get("id")))).duplicate(true)
			var rows: Array = []
			for entry: Dictionary in ManagerModel.rows(profile.get("layers")):
				rows.append({"key": entry["key"], "name": str(entry["key"]).trim_prefix("mods:"), "why": "chain", "state": "missing" if str(entry["key"]).contains("GONE") else "installed"})
			return {"profile": profile, "rows": rows, "status": "ok"}
		"profile.save":
			var saved: Dictionary = ManagerModel.object(params.get("profile")).duplicate(true)
			saved["format"] = "eawr-mod-profile"
			saved["version"] = 1
			saved["order_source"] = "chain"
			if not saved.has("launch"):
				saved["launch"] = {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": null}
			saved["accepted"] = {"chain_fingerprint": "", "load_check": ""}
			store[str(saved["id"])] = saved
			return {"profile": saved.duplicate(true)}
		"profile.delete":
			store.erase(str(params.get("id")))
			return {}
		"chain.resolve":
			var leaf: String = str(params.get("leaf"))
			return {"layers": [layer(leaf)], "rows": [{"key": leaf, "name": leaf, "why": "leaf", "state": "installed"}],
				"edges": [], "diagnostics": [], "launchable": true}
		"shutdown":
			return {}
	return {}

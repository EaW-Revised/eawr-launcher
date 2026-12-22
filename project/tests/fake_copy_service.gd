class_name FakeCopyService
extends FakeProfileService
## FakeProfileService plus the 1.18 copy methods over synthetic files.

## path -> copies; each {copy_id, row, layer, archive, state, bytes, strings}.
var files: Dictionary = {}
var patched: Array[Dictionary] = []
var patch_files: int = 1
var patch_bytes: int = 10
var patch_error: String = ""
var folder: String = "<fixture>/game/corruption/Mods/Test patch"
## The 1.20 patch methods: off for an older service.
var patch_methods: bool = true
var features: Array = []
var draft: Dictionary = {"text": "<patch>\n</patch>\n", "problem": null, "changes": 2, "base_layer": "mods:B1", "notes": []}
var saved: Array[Dictionary] = []
## method -> error code.
var refuse: Dictionary = {}


func add_copy(path: String, row: String, state: String, bytes: PackedByteArray, archive: Variant = null) -> String:
	var copies: Array = files.get_or_add(path, [])
	var id: String = "%s|%s" % [path, row]
	copies.append({"copy_id": id, "row": row, "layer": row, "archive": archive, "size": bytes.size(),
		"sha256": str(hash(bytes)), "state": state, "reason": null, "cause": null, "bytes": bytes, "strings": []})
	return id


func copy_of(id: String) -> Dictionary:
	for path: String in files:
		for copy: Dictionary in ManagerModel.rows(files[path]):
			if copy["copy_id"] == id:
				return copy
	return {}


func send_line(line: String) -> bool:
	var request: Dictionary = ManagerModel.object(JSON.parse_string(line))
	var method: String = str(request.get("method"))
	var params: Dictionary = ManagerModel.object(request.get("params"))
	if method == "patch.copy" and not patch_error.is_empty():
		_outbox.append(JSON.stringify({"id": request.get("id"), "error": {"code": patch_error, "message": "refused"}}))
		return true
	if refuse.has(method):
		_outbox.append(JSON.stringify({"id": request.get("id"), "error": {"code": refuse[method], "message": "refused here"}}))
		return true
	return super.send_line(line)


func _answer(method: String, params: Dictionary) -> Dictionary:
	match method:
		"hello":
			var result: Dictionary = super._answer(method, params)
			var names: Array = result["capabilities"]
			names.append_array(["copy.list", "copy.read", "copy.strings", "patch.copy"])
			if patch_methods:
				names.append_array(["patches.draft", "patches.list", "patches.save"])
			return result
		"patches.list":
			var unfit: int = 0
			for feature: Dictionary in ManagerModel.rows(features):
				unfit += 1 if feature.get("state") == "unfit" else 0
			return {"features": features, "unfit": unfit, "left_out": 0, "chain_fingerprint": "x"}
		"patches.draft":
			return draft
		"patches.save":
			saved.append(params.duplicate(true))
			return {"file": "<fixture>/A1/Data/EAWR/Patches/%s.eawpatch" % params.get("name"),
				"kept_copy": "<fixture>/A1/Edited copies/" + str(params.get("path"))}
		"copy.list":
			var listed: Array = []
			for copy: Dictionary in ManagerModel.rows(files.get(str(params.get("path")))):
				var row: Dictionary = copy.duplicate()
				row.erase("bytes")
				row.erase("strings")
				listed.append(row)
			return {"path": params.get("path"), "copies": listed}
		"copy.read":
			var bytes: PackedByteArray = copy_of(str(params.get("copy_id")))["bytes"]
			var from: int = int(str(params.get("offset")))
			var piece: PackedByteArray = bytes.slice(from, from + int(str(params.get("length"))))
			return {"total": bytes.size(), "offset": from, "data": Marshalls.raw_to_base64(piece) if not piece.is_empty() else ""}
		"copy.strings":
			var rows: Array = copy_of(str(params.get("copy_id")))["strings"]
			return {"total": rows.size(), "rows": rows, "next_cursor": null}
		"patch.copy":
			patched.append(params.duplicate(true))
			var ids: Array = params["copy_ids"]
			var paths: Array = []
			if params.get("dry_run") != true:
				for id: String in ids:
					paths.append(folder + "/Data/" + id.get_slice("|", 0).trim_prefix("data/"))
			return {"dry_run": params.get("dry_run"), "files": patch_files, "bytes": patch_bytes, "from_archive": 0,
				"already_there": 0, "folder": folder, "mod_layer": {"key": "mods:Test patch", "root": folder}, "paths": paths.slice(0, 20)}
	return super._answer(method, params)

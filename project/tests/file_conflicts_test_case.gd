class_name FileConflictsTestCase
extends LoadCheckTestCase
## Controlled replies separate request context changes from asynchronous responses.

var files: FileConflictsModel
var manager: ManagerModel


func _open_files(minor: int = 4, capable: bool = true) -> void:
	check(client.start(transport), "transport starts")
	var capabilities: Array[String] = ["loadcheck.start", "loadcheck.result", "loadcheck.cancel"]
	if capable:
		capabilities.append("files.page")
	_answer(1, {"protocol": {"major": 1, "minor": minor}, "service_version": "0.0.0",
		"engine_build": "synthetic", "game_release": "0.0.0", "capabilities": capabilities})
	manager = ManagerModel.new(client)
	gate = manager.load_check
	files = FileConflictsModel.new(client, gate)
	files.settings_directory = "user://test-conflicts-" + Crypto.new().generate_random_bytes(8).hex_encode()
	manager.profile_lists.state.directory = files.settings_directory.path_join("lists")
	manager.file_conflicts = files
	manager.selected = _file_profile()
	manager.game = {"root": "synthetic-game"}
	manager.loaded = true
	manager.selected_status = "ok"
	gate.profile_id = "fixture"


static func _file_profile(id: String = "fixture") -> Dictionary:
	return {"id": id, "name": id, "layers": [{"key": "mods:Leaf", "root": "synthetic-mod"}]}


func _file_page(ready: bool = true, cursor: Variant = null, path: String = "data/xml/shared.xml") -> Dictionary:
	var winner: Dictionary = {"layer": "mods:Leaf", "origin": "loose", "source": "synthetic-leaf",
		"size": 4, "sha256": "a".repeat(64), "role": "win", "identical_to_winner": true}
	var loser: Dictionary = {"layer": "base", "origin": "archive", "source": "fixture.meg",
		"size": 4, "sha256": "b".repeat(64), "role": "lose", "identical_to_winner": false}
	return {"ready": ready, "requires_loadcheck": not ready, "index_version": 1,
		"chain_fingerprint": "c".repeat(64), "total": 201 if ready else 0, "next_cursor": cursor,
		"rows": [{"path": path, "winner": winner, "candidates": [winner, loser], "identical": false}] if ready else [],
		"layers": [{"key": "mods:Leaf", "files": 20, "wins": 12, "loses": 3, "only": 5},
			{"key": "base", "files": 12, "wins": 0, "loses": 12, "only": 0}] if ready else []}


func _sync_files(blocked: bool = false, dirty: bool = false) -> void:
	files.sync(manager.selected, blocked, dirty)


## The file tabs exist only in Advanced mode.
func _files_screen() -> ManagerScreen:
	var screen: ManagerScreen = ManagerTestCase._screen(manager)
	(screen.get_node("%AdvancedMode") as CheckBox).button_pressed = true
	return screen


func _finish_files() -> void:
	client.shutdown()
	var directory: String = files.settings_directory
	if DirAccess.dir_exists_absolute(directory.path_join("lists")):
		for file: String in DirAccess.get_files_at(directory.path_join("lists")):
			DirAccess.remove_absolute(directory.path_join("lists").path_join(file))
		DirAccess.remove_absolute(directory.path_join("lists"))
	if DirAccess.dir_exists_absolute(directory):
		for file: String in DirAccess.get_files_at(directory):
			DirAccess.remove_absolute(directory.path_join(file))
		DirAccess.remove_absolute(directory)

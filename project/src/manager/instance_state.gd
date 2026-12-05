class_name InstanceState
extends RefCounted
## State files are verified by the service, which checks PID and creation time.

var root: String
var rows: Array[Dictionary] = []
var pending: Dictionary = {}
var primary_pending: bool = false
var _seen: Dictionary = {}
var _generation: int = 0
var _completed: int = 0

func _init(user_data: String) -> void:
	root = user_data

func locks_requested() -> void:
	_generation += 1

func locks_received() -> void:
	_completed = _generation

func scan(locks: Dictionary, unreadable: Array[int]) -> void:
	var found: Array[Dictionary] = []
	for id: int in range(1, 9):
		var path: String = state_path(id)
		if not FileAccess.file_exists(path):
			_seen.erase(id)
			continue
		var raw: String = FileAccess.get_file_as_string(path)
		var data: Dictionary = _read_object(raw)
		var identity: String = raw.sha256_text()
		if not _seen.has(id) or str(ManagerState.object(_seen[id]).get("identity", "")) != identity:
			_seen[id] = {"identity": identity, "generation": _generation, "first": Time.get_unix_time_from_system()}
		var profile: String = str(data.get("profile", ""))
		var locked: Array = locks.get(profile, []) if locks.get(profile) is Array else []
		var verified: bool = locked.any(func(number: Variant) -> bool: return int(str(number)) == id)  # JSON numbers are floats
		var uncertain: bool = unreadable.has(id) or profile.is_empty() or _completed <= int(str(ManagerState.object(_seen[id]).get("generation", 0)))
		if not verified and not uncertain:
			continue
		var ticks: int = int(str(data.get("process_start_time", "0")))
		var started: float = float(ticks) / 10000000.0 - 11644473600.0 if ticks > 116444736000000000 else float(str(ManagerState.object(_seen[id]).get("first", 0)))
		found.append({"id": id, "profile": profile, "pid": int(str(data.get("pid", "0"))), "started": started, "verified": verified})
	rows = found

func state_path(id: int) -> String:
	var base: String = root if id == 1 else root.path_join("instances").path_join(str(id))
	return base.path_join("launcher/game-running.json")

func has_row(id: int) -> bool:
	for row: Dictionary in rows:
		if int(str(row.get("id", 0))) == id:
			return true
	return false

func primary_uncertain() -> bool:
	for row: Dictionary in rows:
		if int(str(row.get("id", 0))) == 1 and row.get("verified", false) != true:
			return true
	return false

func locks_verified() -> bool:
	return _completed > 0

func count() -> int:
	var ids: Dictionary = {1: true} if primary_pending else {}
	for row: Dictionary in rows:
		if int(str(row["id"])) != 1 or row.get("verified", false) == true:
			ids[int(str(row["id"]))] = true
	for pid: Variant in pending:
		var id: int = claimed_id(int(str(pid)))
		if id == 0 or not ids.has(id):
			ids[-int(str(pid))] = true
	return ids.size()

## The slot (2..8) whose instances/<n>/.claim names pid (the native launcher started for an extra instance
## claims its slot before it starts the game), or 0 while none does.
func claimed_id(pid: int) -> int:
	for id: int in range(2, 9):
		var claim: String = root.path_join("instances").path_join(str(id)).path_join(".claim")
		if FileAccess.file_exists(claim) and int(str(_read_object(FileAccess.get_file_as_string(claim)).get("pid", 0))) == pid:
			return id
	return 0

## The game's own user-data folder of instance id >= 2: its game runs with APPDATA = instances/<n>/appdata.
func game_folder(id: int) -> String:
	return GameWindowPlace.folder_under_appdata(root.path_join("instances").path_join(str(id)).path_join("appdata"), OS.get_name())

func profile_pending(profile: String) -> bool:
	for entry: Variant in pending.values():
		if str(ManagerState.object(entry).get("profile", "")) == profile:
			return true
	return false

func _read_object(raw: String) -> Dictionary:
	var json: JSON = JSON.new()
	if json.parse(raw) != OK:
		return {}
	return ManagerState.object(json.data)

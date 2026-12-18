class_name WorkshopWatchModel
extends RefCounted
## Metadata polling and atomic background discovery; the service owns all Steam parsing and states.

## A queued or running background refresh ended without publishing (failure, disconnect, unreadable Steam list).
signal refresh_dropped()

const INTERVAL: float = 3.0

var _manager: WeakRef
var manager: ManagerModel:
	get:
		var value: Variant = _manager.get_ref()
		return value if value is ManagerModel else null
var revision: String = ""
var elapsed: float = INTERVAL
var _request: int = -1
var _refreshing: bool = false
var _target_revision: String = ""
var _profile: Dictionary = {}
var _records: Array[Dictionary] = []
var _warnings: Array[Dictionary] = []
var _cursors: Dictionary = {}
var _manifest_failures: int = 0
var _manifest_note: String = ""
var _validating: bool = false
var _validation_note: String = ""
var _validation_before: String = ""
var _queued: bool = false
var _fresh: bool = false
var _pending_snapshot: bool = false
var _snapshot_request: bool = false
var _profiles: Array[Dictionary] = []
var _profile_cursors: Dictionary = {}
var _refresh_profiles: bool = false


func _init(state: ManagerModel) -> void:
	_manager = weakref(state)
	manager.client.response_received.connect(_response)
	manager.client.request_failed.connect(_failed)
	manager.client.state_changed.connect(_state_changed)
	manager.changed.connect(_manager_changed)


func available() -> bool:
	var protocol: Dictionary = ManagerState.object(manager.client.hello_result.get("protocol"))
	return int(str(protocol.get("minor", 0))) >= 5 and manager.client.has_capability("mods.changes")


func prime() -> void:
	# Real startup queues this before game.find/discovery, closing the first-scan/baseline gap.
	if available() and manager.client.state == ModsServiceClient.State.READY and _request < 1:
		elapsed = 0.0
		_send("mods.changes", {})


func tick(delta: float, visible_or_focused: bool) -> void:
	if not visible_or_focused:
		elapsed = 0.0
		return
	if not available() or manager.client.state != ModsServiceClient.State.READY or not manager.loaded:
		return
	elapsed = minf(INTERVAL, elapsed + maxf(0.0, delta))
	if elapsed < INTERVAL or manager.busy or _request > 0:
		return
	elapsed = 0.0
	_send("mods.changes", {} if revision.is_empty() else {"previous": revision})


## Rediscovers in the background like a Steam change does, keeping the profile and the order being edited (issue
## 127: Add folder… or Forget folder after the player cancelled the Save / Discard question). Waits for a poll in
## flight. False when it cannot start now. `fresh`: the folders themselves are searched, as by Refresh, because the
## startup list is answered from the last search and lacks a mod that was just unpacked.
func rediscover(fresh: bool = false) -> bool:
	if manager.busy or _refreshing or manager.client.state != ModsServiceClient.State.READY:
		return false
	_fresh = fresh
	if _request > 0:
		_queued = true
	else:
		_start(revision)
	return true


func rediscovering() -> bool:
	return _refreshing or _queued


func _start(next_revision: String, published: bool = false) -> void:
	_queued = false
	_refreshing = true
	_snapshot_request = published
	_pending_snapshot = _pending_snapshot or published
	_target_revision = next_revision
	_profile = manager.selected.duplicate(true)
	_records.clear()
	_warnings.clear()
	_cursors.clear()
	_profiles.clear()
	_profile_cursors.clear()
	_refresh_profiles = false
	manager.busy = true
	if _fresh:
		_send("mods.discover", ManualFolders.discover_params(manager.names))
	elif manager.client.has_capability("mods.startup"):
		_send("mods.startup", ManualFolders.discover_params(manager.names, {} if published else {"start": true}))
	else:
		_send("mods.discover", ManualFolders.discover_params(manager.names, {"walk_trees": false}))
	manager.changed.emit()


func _send(method: String, params: Dictionary) -> void:
	_request = manager.client.request(method, params)
	if _request < 1:
		_abandon()


func _response(id: int, method: String, result: Dictionary) -> void:
	if id != _request:
		return
	_request = -1
	if method == "mods.changes":
		var next_revision: String = str(result.get("revision", "")) if result.get("complete", false) == true else ""
		if next_revision.is_empty():
			if _queued and not manager.busy:
				_start(revision)
			return # Keep last revision and rows on an unavailable library.
		var changed: bool = result.get("changed", false) == true
		var published: bool = result.get("startup_update", false) == true or _pending_snapshot
		if not changed and not _queued and not published:
			revision = next_revision
			return
		if manager.busy:
			return # The old revision makes the next idle poll retry this change; a queued rediscover waits for it too.
		_start(next_revision, published and not changed and not _queued)
	elif method == "mods.discover" or method == "mods.startup":
		for warning: Dictionary in ManagerState.rows(result.get("warnings")):
			if str(warning.get("code", "")) == "EAWR-MODS-0002":
				_manifest_failures += 1
				_abandon()
				if _manifest_failures >= 3:
					_manifest_note = str(warning.get("message", "Steam's Workshop list could not be read."))
					manager.show_error(_manifest_note)
				return
		_records.append_array(ManagerState.rows(result.get("records")))
		_warnings.append_array(ManagerState.rows(result.get("warnings")))
		if result.get("next_cursor") != null:
			var cursor: String = str(result["next_cursor"])
			if _cursors.has(cursor) or _cursors.size() >= 256:
				_abandon()
				return
			_cursors[cursor] = true
			var page: Dictionary = {"cursor": cursor}
			if method == "mods.discover" and not _fresh: page["walk_trees"] = false
			_send(method, ManualFolders.discover_params(manager.names, page))
		elif method == "mods.startup":
			_refresh_profiles = true
			_send("profile.list", {})
		elif _profile.is_empty():
			_publish({})
		else:
			_send("profile.load", {"id": str(_profile.get("id", ""))})
	elif method == "profile.list":
		_profiles.append_array(ManagerState.rows(result.get("profiles")))
		if result.get("next_cursor") != null:
			var cursor: String = str(result["next_cursor"])
			if _profile_cursors.has(cursor) or _profile_cursors.size() >= 256:
				_abandon()
				return
			_profile_cursors[cursor] = true
			_send("profile.list", {"cursor": cursor})
		elif _profile.is_empty():
			_publish({})
		else:
			_send("profile.load", {"id": str(_profile.get("id", ""))})
	elif method == "profile.load":
		if ManagerState.object(result.get("profile")) != _profile:
			_abandon()
			return
		_publish(result)


func _publish(profile_result: Dictionary) -> void:
	if manager.selected != _profile:
		_abandon()
		return
	revision = _target_revision
	if _snapshot_request: _pending_snapshot = false
	_snapshot_request = false
	_refreshing = false
	_fresh = false
	_manifest_failures = 0
	if not _manifest_note.is_empty() and manager.banner == _manifest_note:
		manager.banner = ""
	_manifest_note = ""
	if not _validation_note.is_empty() and manager.banner == _validation_note:
		manager.banner = ""
	_validation_before = manager.banner
	_validating = not _profile.is_empty()
	manager.workshop_refreshed(_records.duplicate(true), _warnings.duplicate(true), profile_result, _profiles.duplicate(true), _refresh_profiles)


func _manager_changed() -> void:
	if _validating and not manager.busy:
		_validating = false
		_validation_note = manager.banner if manager.banner != _validation_before else ""


func _abandon() -> void:
	_request = -1
	var dropped: bool = _queued or _refreshing
	_queued = false
	_fresh = false
	_snapshot_request = false
	if _refreshing:
		_refreshing = false
		manager.busy = false
	if dropped:
		refresh_dropped.emit()
		manager.changed.emit()


func _failed(id: int, _method: String, _code: String, _message: String, _data: Dictionary) -> void:
	if id == _request:
		_abandon()


func _state_changed(state: ModsServiceClient.State) -> void:
	if state != ModsServiceClient.State.READY:
		_abandon()

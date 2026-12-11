class_name LoadCheckModel
extends RefCounted
## The service owns cache validity, fingerprints and diagnostic severity.

signal changed()
signal progress()
signal finished(launch: bool)
signal confirmation_requested()
signal warnings_ready()
signal play_stopped(reason: String) ## Play was asked for and will not happen, with nothing left to ask.

var play_blocker: Callable = Callable()
var client: ModsServiceClient
var load_notes: LoadNotesModel
var profile_id: String = ""
var report: Dictionary = {}
var groups: Array[Dictionary] = []
var stage: String = ""
var done: int = 0
var total: int = 0
var active: bool = false
var note: String = "not run"
var last_run: String = ""
var play_question: String = ""
var _request: int = -1
var _pending: Dictionary = {}
var _play: bool = false
var _warning_wait: bool = false
var _cancelled: bool = false
var _times: Dictionary = {}
var _seen: Dictionary = {}
var _cursors: Dictionary = {}
var _result_state: String = ""
var check_enabled: Callable = Callable() # unset (standalone use) counts as on

func _init(service: ModsServiceClient) -> void:
	client = service
	load_notes = LoadNotesModel.new(service)
	load_notes.changed.connect(changed.emit)
	client.response_received.connect(_response)
	client.request_failed.connect(_failed)
	client.event_received.connect(_event)

func available() -> bool:
	return client.has_capability("loadcheck.start")

func reset() -> void:
	_abandon_run()
	_pending.clear()
	_cursors.clear()
	_seen.erase(profile_id)
	_times.erase(profile_id)
	profile_id = ""
	load_notes.select_profile("")
	_result_state = ""
	report = {}
	groups.clear()
	stage = ""
	done = 0
	total = 0
	active = false
	note = "not run"
	last_run = ""
	_request = -1
	_play = false
	_warning_wait = false
	_cancelled = false
	changed.emit()

func select_profile(id: String) -> void:
	if id == profile_id and _request > 0:
		return # Revert or Save of the same profile does not interrupt its running check.
	if id != profile_id:
		_abandon_run()
	profile_id = id
	load_notes.select_profile(id)
	_result_state = ""
	_cancelled = false
	_play = false
	_warning_wait = false
	report = {}
	groups.clear()
	note = "out of date" if _seen.has(id) else "not run"
	last_run = str(_times.get(id, ""))
	if available():
		_query(false)

func prepare_play() -> void:
	if _download_blocked(false):
		return
	if active:
		return
	_play = true
	_warning_wait = false
	_cancelled = false
	_query(true)

func run() -> void:
	if active or not available() or profile_id.is_empty():
		return
	_cancelled = false
	_warning_wait = false
	report = {}
	groups.clear()
	stage = "starting"
	done = 0
	total = 0
	active = true
	note = "running"
	_request = _send("loadcheck.start", {"profile": profile_id}, -1)
	changed.emit()

func cancel() -> void:
	if not active:
		return
	if _request < 0 and not _pending.is_empty():
		_abort_query()
		return
	_cancelled = true
	_play = false
	_warning_wait = false
	if _request > 0:
		_send("loadcheck.cancel", {"request": _request})
	elif _pending.is_empty():
		active = false
		note = "cancelled"
		changed.emit()
		finished.emit(false)
		return
	note = "cancelling"
	changed.emit()

func can_skip_play() -> bool:
	return _play and active and not _cancelled

func skip_play() -> void:
	if not can_skip_play() or _download_blocked():
		return
	_abandon_run()
	_play = false
	_warning_wait = false
	note = "skipped for Play"
	changed.emit()
	finished.emit(true)

func confirm_play() -> void:
	if _download_blocked():
		return
	if _play and not active and not _cancelled:
		_play = false
		_warning_wait = false
		finished.emit(true)

func decline_play() -> void:
	_play = false
	_warning_wait = false
	finished.emit(false)

func status() -> String:
	if active:
		if stage.is_empty():
			return "Load check: " + note
		return "Load check: %s - %s %s/%s" % [note, stage, done, total]
	if report.is_empty():
		return "Load check: " + note
	var duration: String = duration_text()
	return "Load check: %s errors, %s warnings (%s)%s" % [
		int(str(report.get("error_count", 0))), int(str(report.get("warning_count", 0))),
		"cached" if last_run == "cached" else "last run " + last_run,
		" — " + duration if not duration.is_empty() else ""]

func _abandon_run() -> void:
	# The running check belongs to the profile being left: stop it and forget its request id,
	# so its late answers (ignored by profile) cannot leave this model waiting on it.
	if _request > 0:
		_send("loadcheck.cancel", {"request": _request})
	_pending.clear()
	_cursors.clear()
	_request = -1
	active = false
	stage = ""

func _abort_query() -> void:
	# A cached-result read is not a run: Cancel only abandons the read and keeps what is cached.
	var was_play: bool = _play
	_pending.clear()
	_cursors.clear()
	_play = false
	_warning_wait = false
	active = false
	if report.is_empty():
		note = _empty_report_note()
	changed.emit()
	if was_play:
		finished.emit(false)

func _query(for_play: bool) -> void:
	active = true
	stage = ""
	done = 0
	total = 0
	_cursors.clear()
	if for_play:
		note = "checking the current load order"
	_send("loadcheck.result", {"profile": profile_id})
	changed.emit()

func _send(method: String, params: Dictionary, timeout: int = 0) -> int:
	var id: int = client.request(method, params, timeout)
	if id > 0:
		_pending[id] = {"method": method, "profile": profile_id, "params": params}
	else:
		active = false
		_play = false
		_warning_wait = false
		note = "service unavailable"
	return id

func _event(id: int, name: String, data: Dictionary) -> void:
	if id != _request or name != "loadcheck.progress":
		return
	stage = str(data.get("stage", ""))
	done = int(str(data.get("done", 0)))
	total = int(str(data.get("total", 0)))
	progress.emit()

func _response(id: int, method: String, result: Dictionary) -> void:
	if not _pending.has(id):
		return
	var entry: Dictionary = _pending[id]
	_pending.erase(id)
	if str(entry["profile"]) != profile_id or method == "loadcheck.cancel":
		if id == _request:
			_request = -1
		return
	if _cancelled:
		active = false
		_request = -1
		report = {}
		groups.clear()
		note = "cancelled"
		changed.emit()
		return
	if method == "loadcheck.start":
		_request = -1
		_times[profile_id] = Time.get_time_string_from_system().left(5)
		_seen[profile_id] = true
		last_run = str(_times[profile_id])
		report = ManagerState.object(result.get("report"))
		if report.is_empty():
			active = false
			var asked: bool = _play
			_play = false
			_warning_wait = false
			note = "The service returned no load check report."
			changed.emit()
			if asked:
				play_stopped.emit(note)
			return
		groups = ManagerState.rows(report.get("diagnostics"))
	else:
		var params: Dictionary = entry["params"]
		var state: String = str(result.get("status", ""))
		if not params.has("cursor"):
			_result_state = state if ["current", "out_of_date", "not_run"].has(state) else ""
			report = ManagerState.object(result.get("report"))
			groups.clear()
		if ["out_of_date", "not_run"].has(state):
			# Service status wins over a contradictory body, including later pages.
			_result_state = state
			report = {}
			groups.clear()
		else:
			groups.append_array(ManagerState.rows(ManagerState.object(result.get("report")).get("diagnostics")))
			if result.get("next_cursor") != null:
				var cursor: String = str(result["next_cursor"])
				if _cursors.has(cursor):
					active = false
					var asked: bool = _play
					_play = false
					_warning_wait = false
					report = {}
					note = "The service repeated a load check page cursor."
					changed.emit()
					if asked:
						play_stopped.emit(note)
					return
				_cursors[cursor] = true
				_send(method, {"profile": profile_id, "cursor": cursor})
				return
	active = false
	if _cancelled:
		note = "cancelled"
		_play = false
		_warning_wait = false
	elif report.is_empty():
		note = _empty_report_note()
		if _play:
			run()
			return
	else:
		_seen[profile_id] = true
		stage = str(report.get("stage", ""))
		if last_run.is_empty():
			last_run = "cached"
		if _play and not _download_blocked():
			if int(str(report.get("error_count", 0))) > 0 or report.get("ok", false) != true:
				play_question = status() + "\nStage reached: " + stage + "\nPlay anyway?"
				confirmation_requested.emit()
			else:
				if int(str(report.get("warning_count", 0))) > 0:
					active = true
					_warning_wait = true
					note = "%d warnings; continuing to PLAY" % int(str(report.get("warning_count", 0)))
					warnings_ready.emit()
				else:
					confirm_play()
	changed.emit()

func _failed(id: int, _method: String, code: String, message: String, data: Dictionary) -> void:
	if not _pending.has(id):
		return
	var entry: Dictionary = _pending[id]
	_pending.erase(id)
	if str(entry["profile"]) != profile_id:
		if id == _request:
			_request = -1
		return
	if str(entry["method"]) == "loadcheck.cancel":
		if not code.ends_with("0009"):
			note = "Cancel failed: " + message
		changed.emit()
		return
	if str(entry["method"]) == "loadcheck.result" and not _play and check_enabled.is_valid() and check_enabled.call() != true:
		return _abort_query() # an automatic cached read, check off: silent
	var offer_override: bool = _play and not _cancelled and code == "EAWR-MODS-SVC-0011"
	var stopped: bool = _play and not _cancelled and not offer_override and code != "EAWR-MODS-SVC-0009"
	_request = -1
	active = false
	_play = offer_override
	_warning_wait = false
	report = {}
	stage = ""
	note = "cancelled" if code == "EAWR-MODS-SVC-0009" else (
		"a load check is already running" if code == "EAWR-MODS-SVC-0010" else message)
	groups = ManagerState.rows(data.get("diagnostics"))
	if offer_override and not _download_blocked():
		play_question = "The load check could not run (%s). Play anyway?" % message
		confirmation_requested.emit()
	changed.emit()
	if stopped:
		play_stopped.emit(note)

func continue_after_warnings() -> void:
	if _warning_wait and active and _play and not _cancelled and _request < 0 and _pending.is_empty():
		active = false
		confirm_play()
		changed.emit()

func _download_blocked(include_report: bool = true) -> bool:
	var message: String = ""
	if play_blocker.is_valid():
		message = str(play_blocker.call())
	if include_report:
		for group: Dictionary in groups:
			if str(group.get("code", "")) == "EAWR-MODS-0010":
				message = "Steam is downloading a profile mod. Wait for Steam to finish before Play."
	if message.is_empty():
		return false
	_play = false
	_warning_wait = false
	play_question = ""
	note = message
	changed.emit()
	finished.emit(false)
	play_stopped.emit(message)
	return true

func _empty_report_note() -> String:
	if _result_state == "out_of_date":
		return "out of date"
	if _result_state == "not_run":
		return "not run"
	return "out of date" if _seen.has(profile_id) else "not run"

func duration_text() -> String:
	var value: Variant = report.get("elapsed_ms")
	var milliseconds: float = 0.0
	if value is float:
		milliseconds = value
	elif value is int:
		var integer: int = value
		milliseconds = float(integer)
	else:
		return ""
	if not is_finite(milliseconds) or milliseconds < 0.0 or milliseconds > 9007199254740991.0 or floorf(milliseconds) != milliseconds:
		return ""
	return "%s ms" % int(milliseconds)

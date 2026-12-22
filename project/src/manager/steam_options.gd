class_name SteamOptions
extends RefCounted
## Mods in the game's Steam launch options (STEAMMOD=<Workshop id>, MODPATH=<folder>; first = highest priority).
## EAWR passes them on as one argument, split by "|". Once the lists have loaded, this selects the profile with exactly
## those mods in that order, or has the service save a new one, and says so in the message line. The player still
## presses Play.

enum Step { WAITING, COMPARING, SETTLING, DONE }

const ARGUMENT: String = "--eawr-steam-mods"
const PROFILE_NAME: String = "From Steam launch options"

var _model: ManagerModel = null
var _arguments: PackedStringArray = PackedStringArray()
var _step: Step = Step.WAITING
var _refreshed: bool = false
var _layers: Array[Dictionary] = []
var _left_out: PackedStringArray = PackedStringArray()
var _queue: Array[String] = []
var _request: int = -1
var _target: String = ""
var _created: bool = false


func _init(model: ManagerModel, text: String) -> void:
	_model = model
	_arguments = text.split("|", false)
	if _arguments.is_empty():
		_step = Step.DONE
		return
	_model.changed.connect(_model_changed)
	_model.client.response_received.connect(_answered)
	_model.client.request_failed.connect(_failed)


func _model_changed() -> void:
	if _model.busy or _model.client.state != ModsServiceClient.State.READY:
		return
	if _step == Step.WAITING and _model.loaded and _model.discovery_complete and not _model.game_root().is_empty():
		_compare()
	elif _step == Step.SETTLING:
		_finish()


func _compare() -> void:
	_find_mods()
	if not _left_out.is_empty() and not _refreshed:
		# The first list can be the one kept from the last start: look at the disk once before calling a mod missing.
		_refreshed = true
		_model.refresh()
		return
	if _layers.is_empty():
		_step = Step.DONE
		if not _left_out.is_empty():
			_say("The mods in your Steam launch options are not installed: %s." % ", ".join(_left_out))
		return
	_queue.clear()
	for profile: Dictionary in _model.user_profiles():
		var id: String = str(profile.get("id", ""))
		if id == str(_model.selected.get("id", "")):
			_queue.push_front(id) # of several matches, the one played last
		elif str(profile.get("status", "")) != "invalid":
			_queue.append(id)
	_step = Step.COMPARING
	_model.busy = true
	_model.changed.emit()
	_load_next()


func _load_next() -> void:
	if _queue.is_empty():
		_create()
		return
	var id: String = _queue.pop_front()
	_request = _model.client.request("profile.load", {"id": id})
	if _request <= 0:
		_wait_again()


## The service is gone. "Try again" loads the lists again, and this starts over with them.
func _wait_again() -> void:
	_step = Step.WAITING
	_model.busy = false


func _answered(id: int, _method: String, result: Dictionary) -> void:
	if _step != Step.COMPARING or id != _request:
		return
	var profile: Dictionary = ManagerState.object(result.get("profile"))
	if not _same_mods(ManagerState.rows(profile.get("layers"))):
		_load_next()
		return
	_target = str(profile.get("id", ""))
	_step = Step.SETTLING
	_model.busy = false
	if str(_model.selected.get("id", "")) == _target:
		_finish()
	else:
		_model.select_profile(_target)


func _failed(id: int, _method: String, code: String, _message: String, _data: Dictionary) -> void:
	if _step != Step.COMPARING or id != _request:
		return
	if code == ServiceProtocol.ERR_TRANSPORT_CLOSED:
		_wait_again()
	else:
		_load_next() # a profile that cannot be read is not the one


## Saved without the order check in front, like an imported collection: the check runs when the profile is opened, so
## the player sees the profile and what is wrong with it.
func _create() -> void:
	var profile: Dictionary = _model._new_profile(_free_name())
	profile["layers"] = _layers.duplicate(true)
	profile["order_source"] = "player"
	profile["separators"] = []
	_target = str(profile["id"])
	_created = true
	_step = Step.SETTLING
	_model.banner = ""
	_model._play_after_save = false
	_model.profile_lists.prepare_save(profile)
	_model._send("profile.save", {"profile": profile})


func _finish() -> void:
	_step = Step.DONE
	if str(_model.selected.get("id", "")) != _target:
		return # the message line already says what failed
	var name: String = str(_model.selected.get("name", ""))
	var text: String = "Selected \"%s\": it has the mods from your Steam launch options." % name
	if _created:
		text = "Made the profile \"%s\" with the mods from your Steam launch options." % name
	if not _left_out.is_empty():
		text += " Not installed, so left out: %s." % ", ".join(_left_out)
	if _model.can_request_play():
		text += " Press Play to start."
	_say(text)


func _say(text: String) -> void:
	_model.show_error(text if _model.banner.is_empty() else _model.banner + "\n" + text)


func _find_mods() -> void:
	_layers.clear()
	_left_out.clear()
	for argument: String in _arguments:
		var value: String = argument.substr(argument.find("=") + 1).strip_edges()
		var workshop: bool = argument.to_upper().begins_with("STEAMMOD=")
		if value.is_empty() or not (workshop or argument.to_upper().begins_with("MODPATH=")):
			continue
		var key: String = "workshop:" + value if workshop else ""
		var folder: String = "" if workshop else _folder(value)
		var record: Dictionary = _record(key, folder)
		if record.is_empty():
			_left_out.append(_model.label_for_key(key) if workshop else folder.get_file())
			continue
		var layer: Dictionary = {"key": str(record["key"]), "root": str(record["root"])}
		if not _layers.has(layer):
			_layers.append(layer)


func _record(key: String, folder: String) -> Dictionary:
	for record: Dictionary in _model.records:
		var root: String = str(record.get("root", ""))
		if not root.is_empty() and (_plain(root) == _plain(folder) if key.is_empty()
				else str(record.get("key", "")).get_slice("#", 0) == key):
			return record
	return {}


## MODPATH is read from the Forces of Corruption folder, the one that holds Mods.
func _folder(value: String) -> String:
	var path: String = value.replace("\\", "/")
	if not path.is_absolute_path():
		path = _model.mods_dir().get_base_dir().path_join(path)
	return path.simplify_path().trim_suffix("/")


func _same_mods(layers: Array[Dictionary]) -> bool:
	if layers.size() != _layers.size():
		return false
	for index: int in layers.size():
		if layers[index].get("key") != _layers[index]["key"] \
				and _plain(str(layers[index].get("root", ""))) != _plain(str(_layers[index]["root"])):
			return false
	return true


func _free_name() -> String:
	var taken: PackedStringArray = PackedStringArray()
	for profile: Dictionary in _model.profiles:
		taken.append(str(profile.get("name", "")).to_lower())
	var name: String = PROFILE_NAME
	var number: int = 2
	while taken.has(name.to_lower()):
		name = "%s %d" % [PROFILE_NAME, number]
		number += 1
	return name


static func _plain(path: String) -> String:
	return path.replace("\\", "/").simplify_path().trim_suffix("/").to_lower()

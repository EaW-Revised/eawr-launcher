class_name SteamOptions
extends RefCounted
## Mods in the game's Steam launch options (STEAMMOD=<Workshop id>, MODPATH=<folder>; first = highest priority).
## EAWR passes them on as one argument, split by "|". Once the lists have loaded, this selects the profile with exactly
## those mods in that order, or has the service save a new one, and says so in the message line. The player still
## presses Play. A mod that is not installed counts in the comparison, so its profile is found and Play names the mod;
## only when no profile has them all is it left out.

enum Step { WAITING, COMPARING, SETTLING, DONE }

const ARGUMENT: String = "--eawr-steam-mods"
const PROFILE_NAME: String = "From Steam launch options"

var _model: ManagerModel = null
var _arguments: PackedStringArray = PackedStringArray()
var _step: Step = Step.WAITING
var _refreshed: bool = false
var _asked: Array[Dictionary] = [] # key and root of every mod, installed or not
var _layers: Array[Dictionary] = [] # the installed ones
var _left_out: PackedStringArray = PackedStringArray()
var _queue: Array[String] = []
var _request: int = -1
var _target: String = ""
var _shorter: String = "" # the first profile with just the installed mods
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
	if _asked.is_empty():
		_step = Step.DONE
		return
	_shorter = ""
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
		_no_full_match()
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
	var layers: Array[Dictionary] = ManagerState.rows(profile.get("layers"))
	if _same_mods(layers, _asked):
		_left_out.clear() # nothing is: the profile has them all
		_select(str(profile.get("id", "")))
		return
	if _shorter.is_empty() and not _layers.is_empty() and _same_mods(layers, _layers):
		_shorter = str(profile.get("id", ""))
	_load_next()


func _no_full_match() -> void:
	if not _shorter.is_empty():
		_select(_shorter)
	elif not _layers.is_empty():
		_create()
	else:
		_step = Step.DONE
		_model.busy = false
		_say("The mods in your Steam launch options are not installed: %s." % ", ".join(_left_out))


func _select(id: String) -> void:
	_target = id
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
	_asked.clear()
	_layers.clear()
	_left_out.clear()
	for argument: String in _arguments:
		var value: String = argument.substr(argument.find("=") + 1).strip_edges()
		var workshop: bool = argument.to_upper().begins_with("STEAMMOD=")
		if value.is_empty() or not (workshop or argument.to_upper().begins_with("MODPATH=")):
			continue
		var folder: String = "" if workshop else _folder(value)
		var layer: Dictionary = {"key": "workshop:" + value if workshop else _folder_key(folder), "root": folder}
		var record: Dictionary = _record(str(layer["key"]) if workshop else "", folder)
		if not record.is_empty():
			layer = {"key": str(record["key"]), "root": str(record["root"])}
		if _asked.has(layer):
			continue
		_asked.append(layer)
		if record.is_empty() or str(record.get("state", "")) == "missing":
			_left_out.append(_model.label_for_key(str(layer["key"])) if workshop else folder.get_file())
		else:
			_layers.append(layer)


func _record(key: String, folder: String) -> Dictionary:
	for record: Dictionary in _model.records:
		var root: String = str(record.get("root", ""))
		if not root.is_empty() and (_plain(root) == _plain(folder) if key.is_empty()
				else _base_key(record.get("key", "")) == key):
			return record
	return {}


## MODPATH is read from the Forces of Corruption folder, the one that holds Mods.
func _folder(value: String) -> String:
	var path: String = value.replace("\\", "/")
	if not path.is_absolute_path():
		path = _model.mods_dir().get_base_dir().path_join(path)
	return path.simplify_path().trim_suffix("/")


## The service's key for a folder in Mods; "" for a folder elsewhere, which only its path tells.
func _folder_key(folder: String) -> String:
	var mods: String = _model.mods_dir().trim_suffix("/") + "/"
	return "mods:" + folder.substr(mods.length()) if folder.to_lower().begins_with(mods.to_lower()) else ""


static func _same_mods(layers: Array[Dictionary], asked: Array[Dictionary]) -> bool:
	if layers.size() != asked.size():
		return false
	for index: int in layers.size():
		var key: String = _base_key(asked[index]["key"])
		var root: String = str(asked[index]["root"])
		if (key.is_empty() or _base_key(layers[index].get("key", "")) != key) \
				and (root.is_empty() or _plain(str(layers[index].get("root", ""))) != _plain(root)):
			return false
	return true


## A mod's key without the variant, in lower case: the same mod whichever of its variants a profile has.
static func _base_key(key: Variant) -> String:
	return str(key).get_slice("#variant:", 0).to_lower()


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

class_name SteamCmdTalk
extends RefCounted
## Turns what SteamCMD prints into fixed results. The text itself goes nowhere else: it can hold the account name.

enum Reason { NONE, NOT_OWNED, OWNERS_ONLY, GONE, DISK, OFFLINE, WAIT, FAILED }

const PROMPT: String = "Steam>"
const REASONS: Dictionary[String, Reason] = {"no subscription": Reason.NOT_OWNED, "missing decryption key": Reason.OWNERS_ONLY,
	"access denied": Reason.OWNERS_ONLY, "file not found": Reason.GONE, "not enough disk space": Reason.DISK, "disk write failure": Reason.DISK,
	"no connection": Reason.OFFLINE, "timeout": Reason.OFFLINE, "rate limit exceeded": Reason.WAIT}
const WORDS: Dictionary[Reason, String] = {
	Reason.NOT_OWNED: "This Steam account does not own Empire at War.",
	Reason.OWNERS_ONLY: "Steam gives this mod only to accounts that own Empire at War.",
	Reason.GONE: "Steam does not offer this mod any more, or it is private.",
	Reason.DISK: "There is not enough free space, or the folder cannot be written.",
	Reason.OFFLINE: "Steam could not be reached.",
	Reason.WAIT: "Steam wants a pause after many tries. Wait a while, then try again.",
	Reason.FAILED: "The download failed. Try again."}

var _bytes: PackedByteArray = PackedByteArray()
var _colours: RegEx = RegEx.create_from_string("\u001b[[][0-9;]*[A-Za-z]")
var _item: RegEx = RegEx.create_from_string("^(Success\\. Downloaded|ERROR! Download) item (\\d+)(?: failed \\((.*)\\))?")
var _game: RegEx = RegEx.create_from_string("^(Success! App|ERROR! Failed to install app) '(\\d+)'(?: .*\\((.*)\\))?")
var _share: RegEx = RegEx.create_from_string("^Update state \\(0x[0-9a-f]+\\) (\\w+)[^,]*, progress: ([0-9.]+)")


## Results in order: {"kind": "ready"}, {"kind": "item", "id", "reason"}, {"kind": "game", "reason"} (Reason.NONE is
## success), {"kind": "progress", "step", "fraction"}.
func feed(received: PackedByteArray) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	_bytes.append_array(received)
	var end: int = _bytes.rfind(10)
	var text: String = _bytes.slice(0, end + 1).get_string_from_utf8() if end >= 0 else ""
	_bytes = _bytes.slice(end + 1)
	# The question for the next command has no line break. It is taken out, so that the same question is reported once.
	var rest: String = _plain(_bytes.get_string_from_ascii())
	if rest.strip_edges() == PROMPT:
		_bytes.clear()
		text += PROMPT + "\n"
	for line: String in _plain(text).split("\n", false):
		while line.begins_with(PROMPT):
			results.append({"kind": "ready"})
			line = line.substr(PROMPT.length())
		_read(line.strip_edges(), results)
	return results


func _plain(text: String) -> String:
	return _colours.sub(text, "", true).replace("\r", "")


func _read(line: String, results: Array[Dictionary]) -> void:
	var found: RegExMatch = _item.search(line)
	if found != null:
		results.append({"kind": "item", "id": found.get_string(2), "reason": _reason(found)})
		return
	found = _game.search(line)
	if found != null and found.get_string(2) == SteamCmdPlaces.APP:
		results.append({"kind": "game", "reason": _reason(found)})
		return
	found = _share.search(line)
	if found != null:
		results.append({"kind": "progress", "step": found.get_string(1), "fraction": clampf(found.get_string(2).to_float() / 100.0, 0.0, 1.0)})


static func _reason(found: RegExMatch) -> Reason:
	if found.get_string(1).begins_with("Success"):
		return Reason.NONE
	return REASONS.get(found.get_string(3).strip_edges().to_lower(), Reason.FAILED)

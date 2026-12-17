class_name SteamCmdLog
extends RefCounted
## Reads the results of one run from SteamCMD's own log. The text goes nowhere else: it holds the account name.

enum Reason { NONE, NOT_OWNED, OWNERS_ONLY, GONE, DISK, OFFLINE, WAIT, LOGIN, FAILED }

const REASONS: Dictionary[String, Reason] = {"no subscription": Reason.NOT_OWNED, "missing decryption key": Reason.OWNERS_ONLY,
	"access denied": Reason.OWNERS_ONLY, "file not found": Reason.GONE, "not enough disk space": Reason.DISK, "disk write failure": Reason.DISK,
	"no connection": Reason.OFFLINE, "timeout": Reason.OFFLINE, "rate limit exceeded": Reason.WAIT}
const WORDS: Dictionary[Reason, String] = {
	Reason.NOT_OWNED: "this Steam account does not own Empire at War",
	Reason.OWNERS_ONLY: "Steam gives this only to accounts that own Empire at War",
	Reason.GONE: "Steam does not offer it any more, or it is private",
	Reason.DISK: "not enough free space, or the folder cannot be written",
	Reason.OFFLINE: "Steam could not be reached",
	Reason.WAIT: "Steam wants a pause after many tries; wait a while, then try again",
	Reason.LOGIN: "the login did not work",
	Reason.FAILED: "the download failed; try again"}

## Item number -> Reason; NONE means it arrived.
var items: Dictionary[String, Reason] = {}
## Only valid when game_known.
var game: Reason = Reason.NONE
var game_known: bool = false
## Why no download started; NONE while the login is open or worked.
var login: Reason = Reason.NONE


static func read(text: String) -> SteamCmdLog:
	var result: SteamCmdLog = SteamCmdLog.new()
	var stamp: RegEx = RegEx.create_from_string("^[[][0-9: -]+] ")
	var item: RegEx = RegEx.create_from_string("(Success\\. Downloaded|ERROR! Download) item (\\d+)(?: failed \\((.*)\\))?")
	var app: RegEx = RegEx.create_from_string("(Success! App|ERROR! Failed to install app) '%s'(?: .*\\((.*)\\))?" % SteamCmdPlaces.APP)
	var refused: RegEx = RegEx.create_from_string("(?:ERROR|FAILED) \\(([^)]*)\\)$")
	for raw: String in text.replace("\r", "").split("\n", false):
		var line: String = stamp.sub(raw, "").strip_edges()
		var found: RegExMatch = item.search(line)
		if found != null:
			result.items[found.get_string(2)] = Reason.NONE if found.get_string(1).begins_with("Success") else _reason(found.get_string(3), Reason.FAILED)
			continue
		found = app.search(line)
		if found != null:
			result.game_known = true
			result.game = Reason.NONE if found.get_string(1).begins_with("Success") else _reason(found.get_string(2), Reason.FAILED)
			continue
		found = refused.search(line)
		if found != null:
			result.login = _reason(found.get_string(1), Reason.LOGIN)
	return result


static func _reason(words: String, otherwise: Reason) -> Reason:
	return REASONS.get(words.strip_edges().to_lower(), otherwise)

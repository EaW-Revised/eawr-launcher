class_name ServiceProtocol
extends RefCounted
## Constants of the eawr-mods-protocol shared with eawr_mods_service.
##
## tools/release.py reads PROTOCOL_MAJOR and PROTOCOL_MIN_MINOR from this file for the release manifest.

const PROTOCOL_MAJOR: int = 1
const PROTOCOL_MIN_MINOR: int = 17
const CLIENT_NAME: String = "eawr-launcher"
## One line, either way, may not exceed this many bytes (1 MiB).
const MAX_LINE_BYTES: int = 1048576
const DEFAULT_TIMEOUT_MSEC: int = 10000

## Errors raised on the launcher side. The service uses EAWR-MODS-SVC-<4 digits>.
const ERR_TIMEOUT: String = "EAWR-MODS-CLI-0001"
const ERR_MALFORMED_LINE: String = "EAWR-MODS-CLI-0002"
const ERR_PROTOCOL_MISMATCH: String = "EAWR-MODS-CLI-0003"
const ERR_TRANSPORT_CLOSED: String = "EAWR-MODS-CLI-0004"
const ERR_SERVICE_NOT_FOUND: String = "EAWR-MODS-CLI-0005"
const ERR_REQUEST_TOO_LARGE: String = "EAWR-MODS-CLI-0006"

## Service error codes the client acts on (the full list is in the protocol document).
const SVC_PROTOCOL_NOT_SUPPORTED: String = "EAWR-MODS-SVC-0006"
## A running game instance holds the profile (or its state file is unreadable): save and delete refuse (1.12).
const SVC_PROFILE_LOCKED: String = "EAWR-MODS-SVC-0016"
## One request of the records helper runs at a time (records.*, gamedata.report, patches.list, patches.draft).
const SVC_BUSY: String = "EAWR-MODS-SVC-0010"


## Parses one protocol line. Returns the value, or null when the text is not valid JSON; unlike
## JSON.parse_string it logs nothing, because a bad line from the other side is data, not an engine error.
static func parse_line(line: String) -> Variant:
	var json: JSON = JSON.new()
	if json.parse(line) != OK:
		return null
	return json.data


static func client_version() -> String:
	var version: String = str(ProjectSettings.get_setting("application/config/version", "0.0.0"))
	return version

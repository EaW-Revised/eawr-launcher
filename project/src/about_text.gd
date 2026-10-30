class_name AboutText
extends RefCounted
## Every version string the launcher shows comes from here: its own version from config/version,
## everything else exactly as the service reports it in hello. Nothing is typed by hand.

const TITLE: String = "EAWR Mods"
const UNKNOWN: String = "unknown"


static func title() -> String:
	return "%s %s" % [TITLE, ServiceProtocol.client_version()]


static func details(hello: Dictionary) -> String:
	var protocol_value: Variant = hello.get("protocol", {})
	var protocol: Dictionary = protocol_value if protocol_value is Dictionary else {}
	var service: String = _text(hello.get("service_version"))
	var parts: PackedStringArray = PackedStringArray([
		"Launcher " + ServiceProtocol.client_version(),
		"Game build " + _text(hello.get("engine_build")),
		"Service " + service,
	])
	# The service fills game_release from its own version today, so it is shown only when it says more.
	var release: String = _text(hello.get("game_release"))
	if release != service and release != UNKNOWN:
		parts.append("Game release " + release)
	parts.append("Protocol %s.%s" % [_text(protocol.get("major")), _text(protocol.get("minor"))])
	return " | ".join(parts)


static func _text(value: Variant) -> String:
	var text: String = str(value) if value != null else ""
	return text if not text.is_empty() else UNKNOWN


## A version cell shows what the service sent; a missing or null version is empty, never "<null>".
static func version_cell(value: Variant) -> String:
	return "" if value == null else str(value)

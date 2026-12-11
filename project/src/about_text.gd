class_name AboutText
extends RefCounted
## Every version string the launcher shows comes from here: its own version from config/version,
## everything else exactly as the service reports it in hello. Nothing is typed by hand.

const TITLE: String = "Revised Launcher"
const UNKNOWN: String = "unknown"


## Release zips do not contain Godot import caches, so load the shipped PNG directly.
static func logo_texture() -> ImageTexture:
	var image: Image = Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes("res://revised-logo.png")) != OK:
		return null
	return ImageTexture.create_from_image(image)


static func title() -> String:
	return "%s %s" % [TITLE, ServiceProtocol.client_version()]


static func set_native_title(setter: Callable) -> void:
	setter.call(title())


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


## What the game's last start ran on, for Copy details ("" when its log has no renderer line yet).
static func renderer(info: Dictionary) -> String:
	if info.is_empty():
		return ""
	return " | Last game start %s %s on %s" % [info["api"], info["level"], info["device"]]


## The header's top line: "Game 0.3.8", or the product name until the service has said which game it is.
static func game_title(hello: Dictionary) -> String:
	var release: String = _text(hello.get("game_release"))
	return TITLE if release == UNKNOWN else "Game " + release


## The header's second line: the launcher version and, when known, the release date of the game build.
static func subtitle(release_date: String) -> String:
	var text: String = "Launcher " + ServiceProtocol.client_version()
	return text + " · game build released " + release_date if not release_date.is_empty() else text


static func field(source: Dictionary, key: String) -> String:
	return _text(source.get(key))


static func _text(value: Variant) -> String:
	var text: String = str(value) if value != null else ""
	return text if not text.is_empty() else UNKNOWN


## A version cell shows what the service sent; a missing or null version is empty, never "<null>".
static func version_cell(value: Variant) -> String:
	return "" if value == null else str(value)

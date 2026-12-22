class_name UpdateRules
extends RefCounted
## Shared safety rules of the updater: relative file paths, version folder names, download hosts.

const HOSTS: PackedStringArray = ["api.github.com", "github.com", "objects.githubusercontent.com",
	"release-assets.githubusercontent.com"]
const MAX_REDIRECTS: int = 5
const NAME_LENGTH: int = 64
## The only host that ever sees the private-channel token (never a redirect target, never plain http).
const TOKEN_HOST: String = "api.github.com"
## Tags of the private channel, and the folder of an installed kit is its whole tag, so a kit can never share
## a folder name (and therefore a ".verified" marker) with a public version.
const KIT_PREFIX: String = "kit-"
## Windows installs update kits (version folders); Linux replaces its AppImage file. A Linux player that is not
## running from an AppImage (the plain zip) has nothing to replace and updates by downloading the new AppImage.
## macOS opens the new version's download page (UpdatePageFlow).
const LINUX_UPDATES: String = "On Linux, update by downloading the new EAWR AppImage."
const MANIFEST_ASSET: String = "update-manifest.json"
const LINUX_MANIFEST_ASSET: String = "update-manifest-linux.json"
const MACOS_MANIFEST_ASSET: String = "update-manifest-macos.json"


## "" where this platform looks for updates, else the reason it does not.
static func platform_blocker() -> String:
	return blocker_for(OS.get_name(), OS.get_environment("APPIMAGE"))


static func blocker_for(os_name: String, appimage: String) -> String:
	if os_name == "Windows" or os_name == HostPlatform.MACOS:
		return ""
	return "" if is_linux_name(os_name) and not appimage.is_empty() else LINUX_UPDATES


static func is_linux_name(os_name: String) -> bool:
	return os_name == "Linux" or os_name == "LinuxBSD"


## The release asset a launcher on this OS reads: Linux and macOS only ever read their own sidecar, Windows its own
## manifest.
static func manifest_asset(os_name: String = "") -> String:
	var platform: String = os_name if not os_name.is_empty() else OS.get_name()
	if platform == HostPlatform.MACOS:
		return MACOS_MANIFEST_ASSET
	return LINUX_MANIFEST_ASSET if is_linux_name(platform) else MANIFEST_ASSET


## Whether a release whose manifest names `manifest_channel` may be installed by a launcher whose setting is
## `setting`. Owner rule 12-07: Preview takes the newer of the preview and stable releases (the setting stays
## "preview"), Stable takes only stable, Private only its own kits. Ordering is UpdateVersion's:
## 0.3.13-preview.N < 0.3.13 < 0.3.14-preview.1, and the feed never offers anything not newer than installed.
static func channel_accepts(setting: String, manifest_channel: String) -> bool:
	if setting == "preview":
		return manifest_channel == "preview" or manifest_channel == "stable"
	return setting == manifest_channel


## A path inside a player folder: relative, forward slashes, no empty / "." / ".." segment, no drive,
## no stream marker, no control characters or Windows-forbidden characters.
static func is_safe_relative(path: String) -> bool:
	if path.is_empty() or path.length() > 260 or path.begins_with("/") or path.contains("\\") or path.contains(":"):
		return false
	for segment: String in path.split("/"):
		if segment.is_empty() or segment == "." or segment == ".." or segment.ends_with(".") or segment.ends_with(" "):
			return false
		for index: int in segment.length():
			var code: int = segment.unicode_at(index)
			if code < 32 or '<>"|?*'.contains(segment[index]):
				return false
	return true


## A single folder name that is safe to join to a directory: letters, digits, dot, dash, underscore.
static func is_safe_name(name: String) -> bool:
	if name.is_empty() or name.length() > NAME_LENGTH or name.begins_with(".") or name.ends_with("."):
		return false
	for index: int in name.length():
		var code: int = name.unicode_at(index)
		var ok: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) \
			or code == 45 or code == 46 or code == 95
		if not ok:
			return false
	return true


## "owner/name" of the private repository, as GitHub spells it. Entered by the player, never part of the source.
static func is_repo_slug(text: String) -> bool:
	var parts: PackedStringArray = text.split("/")
	if parts.size() != 2 or text.length() > 140:
		return false
	for part: String in parts:
		if part.is_empty() or part.length() > 100 or part == "." or part == ".." or part.begins_with("-"):
			return false
		for index: int in part.length():
			var code: int = part.unicode_at(index)
			var ok: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) 				or code == 45 or code == 46 or code == 95
			if not ok:
				return false
	return true


## A GitHub access token: letters, digits, "_" and "-" only, so it can never carry a line break or a space into a
## header, a URL or a log line.
static func is_token(text: String) -> bool:
	if text.length() < 20 or text.length() > 255:
		return false
	for index: int in text.length():
		var code: int = text.unicode_at(index)
		var ok: bool = (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122) 			or code == 45 or code == 95
		if not ok:
			return false
	return true


## True for the private channel's tags ("kit-<version>").
static func is_kit_name(name: String) -> bool:
	return name.begins_with(KIT_PREFIX)


## True when `build` (the service's engine_build, "<label>+<commit>...") is a test kit's: its label is the release
## version with a suffix of its own. A release is labelled with its version alone, a numbered preview or candidate
## with what `release` (the service's game_release) already says.
static func is_kit_build(build: String, release: String) -> bool:
	var label: String = build.get_slice("+", 0)
	if release == "0.0.0" or not build.contains("+") or not label.begins_with(release):
		return false
	var rest: String = label.substr(release.length())
	return not rest.is_empty() and RegEx.create_from_string("^(\\.?[0-9]|-(rc|preview\\.)[0-9]+$)").search(rest) == null


## The token may go only to https://api.github.com (the loopback fake server in tests): never to another host,
## never over plain http.
static func token_allowed(url: String, allow_loopback: bool = false) -> bool:
	var parts: Dictionary = split_url(url)
	if parts.is_empty():
		return false
	var scheme: String = UpdateData.text(parts["scheme"])
	var host: String = UpdateData.text(parts["host"])
	if scheme == "https":
		return host == TOKEN_HOST
	return allow_loopback and scheme == "http" and host == "127.0.0.1"


## "scheme://host:port" of a URL, or "" when it is not a plain http(s) address.
static func origin_of(url: String) -> String:
	var parts: Dictionary = split_url(url)
	if parts.is_empty():
		return ""
	return UpdateData.text(parts["scheme"]) + "://" + UpdateData.text(parts["host"]) + ":" + str(UpdateData.integer(parts["port"]))


## `text` with every occurrence of `secret` replaced, for any message that could reach a log or the screen.
static func redact(text: String, secret: String) -> String:
	if secret.is_empty():
		return text
	return text.replace(secret, "[token removed]")


static func is_sha256(text: String) -> bool:
	if text.length() != 64:
		return false
	for index: int in 64:
		var code: int = text.unicode_at(index)
		if not ((code >= 48 and code <= 57) or (code >= 97 and code <= 102)):
			return false
	return true


## "https://host/path" with an allowed host. allow_loopback additionally accepts http://127.0.0.1[:port]
## (set only by tests against the local fake release server, never by a setting).
static func url_allowed(url: String, allow_loopback: bool = false) -> bool:
	var host: String = host_of(url)
	if host.is_empty():
		return false
	if url.begins_with("https://"):
		return HOSTS.has(host)
	return allow_loopback and url.begins_with("http://") and host == "127.0.0.1"


static func host_of(url: String) -> String:
	return UpdateData.text(split_url(url).get("host"))


## {"scheme", "host", "port", "path"} of an http(s) URL, or {} when it is not a plain one. The authority ends at the
## first "/", "?" or "#"; user info ("@"), backslashes and spaces are refused. The allowlist and the connection both use
## this one reading, so they can never disagree about the host. The path keeps its query and loses the fragment.
static func split_url(url: String) -> Dictionary:
	var marker: int = url.find("://")
	if marker <= 0:
		return {}
	var scheme: String = url.substr(0, marker)
	if scheme != "http" and scheme != "https":
		return {}
	var rest: String = url.substr(marker + 3)
	var end: int = rest.length()
	for stop: String in ["/", "?", "#"]:
		var at: int = rest.find(stop)
		if at >= 0:
			end = mini(end, at)
	var authority: String = rest.substr(0, end)
	if authority.is_empty() or authority.contains("@") or authority.contains("\\") or authority.contains(" "):
		return {}
	var path: String = rest.substr(end)
	if path.contains("#"):
		path = path.substr(0, path.find("#"))
	if not path.begins_with("/"):
		path = "/" + path
	var port: int = 443 if scheme == "https" else 80
	var host: String = authority
	var colon: int = authority.rfind(":")
	if colon >= 0:
		host = authority.substr(0, colon)
		var port_text: String = authority.substr(colon + 1)
		if not port_text.is_valid_int() or int(port_text) < 1 or int(port_text) > 65535:
			return {}
		port = int(port_text)
	if host.is_empty():
		return {}
	return {"scheme": scheme, "host": host.to_lower(), "port": port, "path": path}

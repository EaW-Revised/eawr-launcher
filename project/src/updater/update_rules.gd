class_name UpdateRules
extends RefCounted
## Shared safety rules of the updater: relative file paths, version folder names, download hosts.

const HOSTS: PackedStringArray = ["api.github.com", "github.com", "objects.githubusercontent.com",
	"release-assets.githubusercontent.com"]
const MAX_REDIRECTS: int = 5
const NAME_LENGTH: int = 64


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
	var rest: String = url.substr(url.find("://") + 3) if url.contains("://") else ""
	var end: int = rest.length()
	for stop: String in ["/", "?", "#"]:
		var at: int = rest.find(stop)
		if at >= 0:
			end = mini(end, at)
	var authority: String = rest.substr(0, end)
	if authority.contains("@"):
		return ""
	var colon: int = authority.rfind(":")
	return (authority.substr(0, colon) if colon >= 0 else authority).to_lower()


## {"scheme", "host", "port", "path"} of an http(s) URL; the path keeps its query.
static func split_url(url: String) -> Dictionary:
	var scheme: String = url.substr(0, url.find("://"))
	var rest: String = url.substr(url.find("://") + 3)
	var slash: int = rest.find("/")
	var authority: String = rest if slash < 0 else rest.substr(0, slash)
	var path: String = "/" if slash < 0 else rest.substr(slash)
	var port: int = 443 if scheme == "https" else 80
	var colon: int = authority.rfind(":")
	var host: String = authority
	if colon >= 0:
		host = authority.substr(0, colon)
		port = int(authority.substr(colon + 1))
	return {"scheme": scheme, "host": host, "port": port, "path": path}

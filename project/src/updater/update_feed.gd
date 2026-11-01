class_name UpdateFeed
extends RefCounted
## Picks the update candidate from a GitHub "list releases" answer.

const MANIFEST_ASSET: String = "update-manifest.json"
const MAX_BYTES: int = 2097152


## {"ok": bool, "error": String, "update": bool, "candidate": Dictionary}
## candidate: tag, version, prerelease, notes, manifest_url, assets {name: url}.
## The newest valid release of the channel wins by version (never by list order); it counts as an update only
## when it is newer than both the installed version and the highest version this channel already accepted.
static func choose(listing_text: String, channel: String, installed: String, highest: String = "",
		allow_loopback: bool = false) -> Dictionary:
	if listing_text.to_utf8_buffer().size() > MAX_BYTES:
		return _result(false, "release list is too large")
	var json: JSON = JSON.new()
	if json.parse(listing_text) != OK or not json.data is Array:
		return _result(false, "release list is not a JSON array")
	var best: Dictionary = {}
	for entry: Variant in json.data:
		if not entry is Dictionary:
			continue
		var release: Dictionary = entry
		var tag: String = str(release.get("tag_name", ""))
		if release.get("draft") == true or not UpdateVersion.is_valid(tag):
			continue
		var pre: bool = release.get("prerelease") == true
		if channel != "preview" and (pre or UpdateVersion.is_prerelease(tag)):
			continue
		if best.is_empty() or UpdateVersion.compare(tag, str(best["tag_name"])) > 0:
			best = release
	if best.is_empty():
		return _result(true, "")
	var tag: String = str(best["tag_name"])
	var floor_version: String = installed if highest.is_empty() or UpdateVersion.compare(installed, highest) >= 0 else highest
	if UpdateVersion.compare(tag, floor_version) <= 0:
		return _result(true, "")
	return _candidate(best, tag, allow_loopback)


static func _candidate(release: Dictionary, tag: String, allow_loopback: bool) -> Dictionary:
	var assets: Dictionary = {}
	var manifest_count: int = 0
	var list_value: Variant = release.get("assets", [])
	var list: Array = list_value if list_value is Array else []
	for entry: Variant in list:
		if not entry is Dictionary:
			continue
		var asset: Dictionary = entry
		var name: String = str(asset.get("name", ""))
		var url: String = str(asset.get("browser_download_url", ""))
		if name.is_empty() or assets.has(name):
			return _result(false, "release lists asset %s twice or without a name" % name.left(60))
		if not UpdateRules.url_allowed(url, allow_loopback):
			return _result(false, "release asset %s has a URL that is not allowed" % name.left(60))
		assets[name] = url
		if name == MANIFEST_ASSET:
			manifest_count += 1
	if manifest_count != 1:
		return _result(false, "release %s has no update manifest: download it manually" % tag)
	var candidate: Dictionary = {
		"tag": tag, "version": tag.trim_prefix("v"), "prerelease": release.get("prerelease") == true,
		"notes": str(release.get("body", "")).left(20000), "manifest_url": assets[MANIFEST_ASSET], "assets": assets,
	}
	var answer: Dictionary = _result(true, "")
	answer["update"] = true
	answer["candidate"] = candidate
	return answer


static func _result(ok: bool, error: String) -> Dictionary:
	return {"ok": ok, "error": error, "update": false, "candidate": {}}

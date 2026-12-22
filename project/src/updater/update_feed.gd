class_name UpdateFeed
extends RefCounted
## Picks the update candidate from a GitHub "list releases" answer.

const MANIFEST_ASSET: String = UpdateRules.MANIFEST_ASSET
const MAX_BYTES: int = 2097152
const MAX_KITS: int = 20


## {"ok": bool, "error": String, "update": bool, "candidate": Dictionary}
## candidate: tag, version, prerelease, notes, manifest_url, assets {name: url}.
## The newest valid release of the channel wins by version (never by list order); it counts as an update only
## when it is newer than both the installed version and the highest version this channel already accepted.
## One exception (issue #96): the running launcher is older than that highest version and the version is already
## installed (`highest_ready`): it is offered, so "Install and restart" switches this launcher to it.
static func choose(listing_text: String, channel: String, installed: String, highest: String = "",
		allow_loopback: bool = false, highest_ready: bool = false, os_name: String = "") -> Dictionary:
	if listing_text.to_utf8_buffer().size() > MAX_BYTES:
		return _result(false, "release list is too large")
	var json: JSON = JSON.new()
	if json.parse(listing_text) != OK or not json.data is Array:
		return _result(false, "release list is not a JSON array")
	var best: Dictionary = {}
	var manifest_asset: String = UpdateRules.manifest_asset(os_name)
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
		# Not every release has a Mac app: one without is no update for a Mac, and no error.
		if manifest_asset == UpdateRules.MACOS_MANIFEST_ASSET and not _lists(release, manifest_asset):
			continue
		if best.is_empty() or UpdateVersion.compare(tag, str(best["tag_name"])) > 0:
			best = release
	if best.is_empty():
		return _result(true, "")
	var tag: String = str(best["tag_name"])
	var floor_version: String = installed if highest.is_empty() or UpdateVersion.compare(installed, highest) >= 0 else highest
	var is_installed_highest: bool = highest_ready and not highest.is_empty() and UpdateVersion.compare(tag, highest) == 0 		and UpdateVersion.compare(tag, installed) > 0
	if UpdateVersion.compare(tag, floor_version) <= 0 and not is_installed_highest:
		return _result(true, "")
	return _candidate(best, tag, allow_loopback, manifest_asset)


static func _lists(release: Dictionary, asset_name: String) -> bool:
	for entry: Variant in UpdateData.list(release.get("assets")):
		if UpdateData.dict(entry).get("name") == asset_name:
			return true
	return false


## The newest stable release when the installed version is a preview newer than it, flagged `downgrade`
## (launcher#223); no update otherwise, or when this store already accepted a newer stable. Same shape as choose().
static func older_stable(listing_text: String, installed: String, highest_stable: String = "",
		allow_loopback: bool = false, os_name: String = "") -> Dictionary:
	if not UpdateVersion.is_prerelease(installed):
		return _result(true, "")
	# From nothing installed, the stable channel's choice is simply its newest release.
	var answer: Dictionary = choose(listing_text, "stable", "0.0.0", "", allow_loopback, false, os_name)
	if answer["update"] != true:
		return answer
	var candidate: Dictionary = answer["candidate"]
	var version: String = str(candidate["version"])
	if UpdateVersion.compare(version, installed) >= 0 \
			or (not highest_stable.is_empty() and UpdateVersion.compare(version, highest_stable) < 0):
		return _result(true, "")
	candidate["downgrade"] = true
	return answer


static func _candidate(release: Dictionary, tag: String, allow_loopback: bool, manifest_asset: String) -> Dictionary:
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
		if name == manifest_asset:
			manifest_count += 1
	if manifest_count != 1:
		return _result(false, "release %s has no update manifest: download it manually" % tag)
	var candidate: Dictionary = {
		"tag": tag, "version": tag.trim_prefix("v"), "prerelease": release.get("prerelease") == true,
		"notes": str(release.get("body", "")).left(20000), "manifest_url": assets[manifest_asset], "assets": assets,
	}
	var answer: Dictionary = _result(true, "")
	answer["update"] = true
	answer["candidate"] = candidate
	return answer


## The private channel's listing: only non-draft releases whose tag is "kit-<version>", newest first (by version, then
## publish time). Unlike choose() nothing is filtered by what is installed: every kit is listed, and a kit that is
## older than the installed version is flagged `older` so the caller can ask before it goes backwards.
## {"ok", "error", "kits": Array of candidate dictionaries}. A candidate has tag, version, folder (the tag), notes,
## manifest_url, assets {name: API url}, private = true. Asset URLs are the API's `url` (they need the token), never
## browser_download_url (which does not work for a private repository).
static func choose_private(listing_text: String, installed: String, allow_loopback: bool = false, os_name: String = "") -> Dictionary:
	if listing_text.to_utf8_buffer().size() > MAX_BYTES:
		return _kits(false, "release list is too large", [])
	var json: JSON = JSON.new()
	if json.parse(listing_text) != OK or not json.data is Array:
		return _kits(false, "release list is not a JSON array", [])
	var kits: Array[Dictionary] = []
	var seen: Dictionary = {}
	for entry: Variant in json.data:
		if not entry is Dictionary:
			continue
		var release: Dictionary = entry
		var tag: String = str(release.get("tag_name", ""))
		if release.get("draft") == true or not UpdateRules.is_kit_name(tag) or seen.has(tag):
			continue
		var version: String = tag.trim_prefix(UpdateRules.KIT_PREFIX)
		if not UpdateVersion.is_valid(version) or version.begins_with("v") or not UpdateRules.is_safe_name(tag):
			continue
		seen[tag] = true
		var kit: Dictionary = _kit(release, tag, version, installed, allow_loopback, UpdateRules.manifest_asset(os_name))
		if not kit.is_empty():
			kits.append(kit)
	kits.sort_custom(_newer_kit)
	return _kits(true, "", kits.slice(0, MAX_KITS))


static func _kit(release: Dictionary, tag: String, version: String, installed: String, allow_loopback: bool, manifest_asset: String) -> Dictionary:
	var assets: Dictionary = {}
	var list_value: Variant = release.get("assets", [])
	for entry: Variant in list_value if list_value is Array else []:
		if not entry is Dictionary:
			continue
		var asset: Dictionary = entry
		var name: String = str(asset.get("name", ""))
		var url: String = str(asset.get("url", ""))
		if name.is_empty() or assets.has(name) or not UpdateRules.url_allowed(url, allow_loopback):
			return {}
		assets[name] = url
	if not assets.has(manifest_asset):
		return {}
	return {
		"tag": tag, "version": version, "folder": tag, "private": true, "prerelease": false,
		"published": str(release.get("published_at", "")), "notes": str(release.get("body", "")).left(20000),
		"manifest_url": assets[manifest_asset], "assets": assets,
		"older": UpdateVersion.compare(version, installed) < 0,
	}


static func _newer_kit(a: Dictionary, b: Dictionary) -> bool:
	var order: int = UpdateVersion.compare(str(a["version"]), str(b["version"]))
	if order != 0:
		return order > 0
	if str(a["published"]) != str(b["published"]):
		return str(a["published"]) > str(b["published"])
	return str(a["tag"]) > str(b["tag"])


static func _kits(ok: bool, error: String, kits: Array[Dictionary]) -> Dictionary:
	return {"ok": ok, "error": error, "kits": kits}


static func _result(ok: bool, error: String) -> Dictionary:
	return {"ok": ok, "error": error, "update": false, "candidate": {}}

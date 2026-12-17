extends TestCase
## Versions, safety rules, manifest, release feed and settings of the updater (no network, no disk but user://).


func test_version_order() -> void:
	check_equal(UpdateVersion.compare("v0.3.1", "0.3.2"), -1, "patch order")
	check_equal(UpdateVersion.compare("0.10.0", "0.9.9"), 1, "numeric, not lexicographic")
	check_equal(UpdateVersion.compare("0.3.2-preview.1", "0.3.2"), -1, "preview sorts before release")
	check_equal(UpdateVersion.compare("0.3.2-preview.2", "0.3.2-preview.10"), -1, "numeric preview identifiers")
	check_equal(UpdateVersion.compare("1.0.0", "1.0.0"), 0, "equal")
	check(not UpdateVersion.is_valid("1.2"), "two parts rejected")
	check(not UpdateVersion.is_valid("v1.2.x"), "letters rejected")
	check(not UpdateVersion.is_valid("1.2.3-"), "empty suffix rejected")
	check_equal(UpdateVersion.compare("junk", "0.0.1"), -1, "invalid sorts lowest")


func test_four_part_hotfix_versions() -> void:
	var table: Array = [
		["0.3.8.1", "0.3.8", 1], ["0.3.8", "0.3.8.1", -1], ["0.3.8.1", "0.3.9", -1], ["0.3.9", "0.3.8.1", 1],
		["0.3.10", "0.3.9", 1], ["0.3.10", "0.3.9.9", 1], ["0.3.8.10", "0.3.8.9", 1], ["0.3.8.2", "0.3.8.10", -1],
		["0.3.8.0", "0.3.8", 0], ["v0.3.8.1", "0.3.8.1", 0], ["0.3.8.1-preview.1", "0.3.8.1", -1],
		["0.3.8.1-preview.1", "0.3.8", 1], ["0.3.8.1", "0.3.8-preview.1", 1],
	]
	for row: Array in table:
		check_equal(UpdateVersion.compare(str(row[0]), str(row[1])), row[2], "%s vs %s" % [row[0], row[1]])
	for good: String in ["0.3.8.1", "v0.3.8.1", "0.3.8.1-preview.2", "1.2.3.4"]:
		check(UpdateVersion.is_valid(good), "valid: " + good)
	for bad: String in ["0.3.8.1.2", "0.3.8.", "0.3.8.x", "0.3.8.-1", "0.3.8.+1", "0.3.8.1234567", "0.3..8", ".3.8.1", "0.3.8.1-", "0.3.8.1 2", "1.2", "1", ""]:
		check(not UpdateVersion.is_valid(bad), "malformed: " + bad)
	check_equal(UpdateVersion.compare("0.3.8.1.2", "0.0.1"), -1, "five parts sort lowest")
	check(UpdateVersion.is_prerelease("0.3.8.1-preview.1"), "4-part preview")


func test_four_part_manifest_and_feed() -> void:
	var data: Dictionary = _good_manifest()
	data["tag"] = "v0.3.8.1"
	data["version"] = "0.3.8.1"
	var result: Dictionary = UpdateManifest.parse(JSON.stringify(data), "v0.3.8.1", "stable")
	check(UpdateData.flag(result["ok"]), "4-part manifest accepted: " + str(result["error"]))
	data["version"] = "0.3.8"
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(data), "v0.3.8.1", "stable")["ok"]), "tag 0.3.8.1 vs version 0.3.8 disagree")
	data["tag"] = "v0.3.8.1.2"
	data["version"] = "0.3.8.1.2"
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(data))["ok"]), "5-part manifest rejected")
	var entries: Array = [UpdateFixture.listing("v0.3.8"), UpdateFixture.listing("v0.3.8.1"), UpdateFixture.listing("v0.3.7")]
	var pick: Dictionary = UpdateFeed.choose(_listing(entries), "stable", "0.3.8")
	check(UpdateData.flag(pick["update"]), "hotfix is an update over 0.3.8")
	check_equal(pick["candidate"]["tag"], "v0.3.8.1", "hotfix is the newest")
	check(not UpdateData.flag(UpdateFeed.choose(_listing(entries), "stable", "0.3.8.1")["update"]), "hotfix installed: nothing newer")
	var newer: Array = [UpdateFixture.listing("v0.3.8.1"), UpdateFixture.listing("v0.3.9")]
	check_equal(UpdateFeed.choose(_listing(newer), "stable", "0.3.8.1")["candidate"]["tag"], "v0.3.9", "0.3.9 beats 0.3.8.1")


func test_safe_paths_and_names() -> void:
	for good: String in ["EAWR.exe", "launcher/src/main.gd", "Revised/Data/a b.xml"]:
		check(UpdateRules.is_safe_relative(good), "safe: " + good)
	for bad: String in ["", "/abs", "a/../b", "a//b", "C" + ":/x", "a\\b", "a/./b", "x.txt:stream", "a/b/", "con<", "bad.", ".."]:
		check(not UpdateRules.is_safe_relative(bad), "unsafe: " + bad)
	check(UpdateRules.is_safe_name("0.3.2"), "version name")
	check(not UpdateRules.is_safe_name("../x"), "name with slash")
	check(not UpdateRules.is_safe_name(".hidden"), "leading dot")


func test_url_rules() -> void:
	check(UpdateRules.url_allowed("https://github.com/a/b"), "github")
	check(UpdateRules.url_allowed("https://release-assets.githubusercontent.com/x?y=1"), "asset host")
	check(not UpdateRules.url_allowed("http://github.com/a"), "plain http refused")
	check(not UpdateRules.url_allowed("https://evil.example/a"), "unknown host refused")
	check(not UpdateRules.url_allowed("https://github.com@evil.example/a"), "userinfo refused")
	check_equal(UpdateRules.host_of("https://github.com?x@evil.example/a"), "github.com", "the host ends at the query")
	check_equal(UpdateRules.split_url("https://github.com?x@evil.example/a")["path"], "/?x@evil.example/a", "the rest is path")
	check_equal(UpdateRules.host_of("https://github.com#@evil.example/a"), "github.com", "the host ends at the fragment")
	check(not UpdateRules.url_allowed("https://evil.example?@github.com/a"), "a lookalike after the query is not the host")
	check(not UpdateRules.url_allowed("https://github.com\\@evil.example/a"), "backslash refused")
	check(not UpdateRules.url_allowed("https://github.com:notaport/a"), "bad port refused")
	check_equal(UpdateRules.split_url("https://github.com?x=1")["path"], "/?x=1", "query kept, path gets a slash")
	check_equal(UpdateRules.split_url("http://127.0.0.1:8000/a#frag")["port"], 8000, "port read")
	check(UpdateRules.split_url("https://user@github.com/a").is_empty(), "split refuses user info")
	check(not UpdateRules.url_allowed("http://127.0.0.1:8000/a"), "loopback refused by default")
	check(UpdateRules.url_allowed("http://127.0.0.1:8000/a", true), "loopback only when a test allows it")


func _good_manifest() -> Dictionary:
	var tree: Dictionary = UpdateFixture.files()
	var zip: String = UpdateFixture.temp_dir("manifest").path_join(UpdateFixture.ARCHIVE)
	UpdateFixture.write_zip(zip, tree)
	return UpdateFixture.manifest(tree, zip)


func _parse(data: Dictionary) -> Dictionary:
	return UpdateManifest.parse(JSON.stringify(data), "v0.3.2", "stable")


func test_manifest_valid() -> void:
	var result: Dictionary = _parse(_good_manifest())
	check(UpdateData.flag(result["ok"]), "valid manifest: " + str(result["error"]))


func test_manifest_rejections() -> void:
	var cases: Dictionary = {}
	var data: Dictionary = _good_manifest()
	data["schema"] = 2
	cases["schema"] = data
	data = _good_manifest()
	data["signature"] = "abc"
	cases["non-empty signature"] = data
	data = _good_manifest()
	data["tag"] = "v0.3.3"
	cases["tag mismatch"] = data
	data = _good_manifest()
	data["channel"] = "preview"
	cases["channel mismatch"] = data
	data = _good_manifest()
	UpdateData.dict(UpdateData.list(data["files"])[0])["path"] = "../evil"
	cases["unsafe path"] = data
	data = _good_manifest()
	UpdateData.dict(UpdateData.list(data["files"])[0])["sha256"] = "XYZ"
	cases["bad hash"] = data
	data = _good_manifest()
	UpdateData.list(data["files"]).append(UpdateData.dict(UpdateData.list(data["files"])[0]).duplicate())
	cases["duplicate path"] = data
	data = _good_manifest()
	UpdateData.dict(UpdateData.list(data["files"])[1])["path"] = str(UpdateData.dict(UpdateData.list(data["files"])[0])["path"]).to_upper()
	cases["case collision"] = data
	data = _good_manifest()
	UpdateData.dict(UpdateData.list(data["files"])[0])["component"] = "other"
	cases["unknown component"] = data
	data = _good_manifest()
	UpdateData.dict(data["archive"])["name"] = "../x.zip"
	cases["archive name"] = data
	data = _good_manifest()
	data["project"] = "other"
	cases["project"] = data
	for label: String in cases:
		check(not UpdateData.flag(_parse(UpdateData.dict(cases[label]))["ok"]), "rejected: " + label)
	check(not UpdateData.flag(UpdateManifest.parse("[1]")["ok"]), "array rejected")
	check(not UpdateData.flag(UpdateManifest.parse("{\"schema\": 1, \"schema\": 1}")["ok"]), "duplicate key rejected")
	check(not UpdateData.flag(UpdateManifest.parse("not json")["ok"]), "garbage rejected")


func test_duplicate_key_scanner() -> void:
	check(UpdateManifest.has_duplicate_keys('{"a":1,"b":{"a":2},"a":3}'), "outer repeat")
	check(not UpdateManifest.has_duplicate_keys('{"a":1,"b":{"a":2},"c":[{"a":1},{"a":2}]}'), "same key in different objects is fine")
	check(UpdateManifest.has_duplicate_keys('{"x":[{"k":1,"k":2}]}'), "repeat inside an array element")
	check(not UpdateManifest.has_duplicate_keys('{"a":"he said \\"a\\":1","b":1}'), "quoted text is not a key")


func _listing(entries: Array) -> String:
	return JSON.stringify(entries)


func test_feed_channels_and_order() -> void:
	var entries: Array = [UpdateFixture.listing("v0.3.1"), UpdateFixture.listing("v0.3.3-preview.1", true),
		UpdateFixture.listing("v0.3.2")]
	var stable: Dictionary = UpdateFeed.choose(_listing(entries), "stable", "0.3.1")
	check(UpdateData.flag(stable["ok"]) and UpdateData.flag(stable["update"]), "stable update found")
	check_equal(stable["candidate"]["tag"], "v0.3.2", "stable ignores the preview and list order")
	var preview: Dictionary = UpdateFeed.choose(_listing(entries), "preview", "0.3.1")
	check_equal(preview["candidate"]["tag"], "v0.3.3-preview.1", "preview takes the newest of both")
	check(not UpdateData.flag(UpdateFeed.choose(_listing(entries), "stable", "0.3.2")["update"]), "installed is newest")
	check(not UpdateData.flag(UpdateFeed.choose(_listing(entries), "stable", "0.3.0", "0.3.2")["update"]), "watermark blocks an offer that is not newer")


func test_preview_channel_takes_a_newer_stable() -> void:
	# Owner rule 12-07: the order is 0.3.13-preview.N < 0.3.13 < 0.3.14-preview.1, preview users get the stable build
	# when it is newer than what they run, and the setting stays "preview".
	check_equal(UpdateVersion.compare("0.3.13-preview.3", "0.3.13"), -1, "preview.N is below its release")
	check_equal(UpdateVersion.compare("0.3.13", "0.3.14-preview.1"), -1, "a release is below the next preview")
	var stable_news: Array = [UpdateFixture.listing("v0.3.13-preview.2", true), UpdateFixture.listing("v0.3.13")]
	var offer: Dictionary = UpdateFeed.choose(_listing(stable_news), "preview", "0.3.13-preview.2")
	check(UpdateData.flag(offer["update"]), "preview user on preview.2 is offered the stable 0.3.13")
	check_equal(UpdateData.dict(offer["candidate"])["tag"], "v0.3.13", "the stable release is the candidate")
	var stable_manifest: Dictionary = _good_manifest()
	stable_manifest["tag"] = "v0.3.13"
	stable_manifest["version"] = "0.3.13"
	var accepted: Dictionary = UpdateManifest.parse(JSON.stringify(stable_manifest), "v0.3.13", "preview")
	check(UpdateData.flag(accepted["ok"]), "the preview channel accepts a stable manifest: " + str(accepted["error"]))
	var preview_manifest: Dictionary = stable_manifest.duplicate(true)
	preview_manifest["tag"] = "v0.3.13-preview.2"
	preview_manifest["version"] = "0.3.13-preview.2"
	preview_manifest["channel"] = "preview"
	check(UpdateData.flag(UpdateManifest.parse(JSON.stringify(preview_manifest), "v0.3.13-preview.2", "preview")["ok"]), "preview manifest on preview")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(preview_manifest), "v0.3.13-preview.2", "stable")["ok"]), "the stable channel still refuses a preview manifest")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(stable_manifest), "v0.3.13", "private")["ok"]), "private never takes a public manifest")
	for pair: Array in [["stable", "stable", true], ["stable", "preview", false], ["preview", "stable", true], ["preview", "preview", true],
			["preview", "private", false], ["private", "private", true], ["private", "stable", false], ["private", "preview", false]]:
		check_equal(UpdateRules.channel_accepts(str(pair[0]), str(pair[1])), pair[2], "channel %s takes manifest %s" % [pair[0], pair[1]])


func test_preview_user_on_stable_is_never_downgraded_and_moves_back_to_preview() -> void:
	# After the stable 0.3.13 is installed on the preview channel (highest[preview] = 0.3.13):
	var old_preview: Array = [UpdateFixture.listing("v0.3.13-preview.3", true), UpdateFixture.listing("v0.3.13")]
	check(not UpdateData.flag(UpdateFeed.choose(_listing(old_preview), "preview", "0.3.13", "0.3.13")["update"]), "a lower preview of the same version is no offer")
	check(not UpdateData.flag(UpdateFeed.choose(_listing(old_preview), "preview", "0.3.13", "")["update"]), "also without a watermark")
	var older_stable: Array = [UpdateFixture.listing("v0.3.12"), UpdateFixture.listing("v0.3.13-preview.3", true)]
	check(not UpdateData.flag(UpdateFeed.choose(_listing(older_stable), "preview", "0.3.14-preview.1", "0.3.14-preview.1")["update"]), "an older stable is never offered")
	var later: Array = old_preview + [UpdateFixture.listing("v0.3.14-preview.1", true)]
	var back: Dictionary = UpdateFeed.choose(_listing(later), "preview", "0.3.13", "0.3.13")
	check(UpdateData.flag(back["update"]), "a newer preview is offered again")
	check_equal(UpdateData.dict(back["candidate"])["tag"], "v0.3.14-preview.1", "the next preview moves the player back to preview builds")
	var stable_user: Dictionary = UpdateFeed.choose(_listing(later), "stable", "0.3.12")
	check_equal(UpdateData.dict(stable_user["candidate"])["tag"], "v0.3.13", "a stable user still gets only the stable build")



func test_feed_skips_drafts_and_bad_tags() -> void:
	var draft: Dictionary = UpdateFixture.listing("v9.9.9")
	draft["draft"] = true
	var result: Dictionary = UpdateFeed.choose(_listing([draft, UpdateFixture.listing("nightly"), UpdateFixture.listing("v0.3.2")]), "stable", "0.3.1")
	check_equal(result["candidate"]["tag"], "v0.3.2", "draft and non-version tags skipped")


func test_feed_failures() -> void:
	var no_manifest: Dictionary = UpdateFixture.listing("v0.3.2")
	UpdateData.list(no_manifest["assets"]).remove_at(0)
	check(not UpdateData.flag(UpdateFeed.choose(_listing([no_manifest]), "stable", "0.3.1")["ok"]), "release without a manifest is not updatable")
	var foreign: Dictionary = UpdateFixture.listing("v0.3.2", false, "https://evil.example/x")
	check(not UpdateData.flag(UpdateFeed.choose(_listing([foreign]), "stable", "0.3.1")["ok"]), "foreign asset host refused")
	var twice: Dictionary = UpdateFixture.listing("v0.3.2")
	UpdateData.list(twice["assets"]).append(UpdateData.dict(UpdateData.list(twice["assets"])[0]).duplicate())
	check(not UpdateData.flag(UpdateFeed.choose(_listing([twice]), "stable", "0.3.1")["ok"]), "duplicate asset names refused")
	check(not UpdateData.flag(UpdateFeed.choose("{}", "stable", "0.3.1")["ok"]), "non-array listing refused")
	check(UpdateData.flag(UpdateFeed.choose("[]", "stable", "0.3.1")["ok"]), "empty listing is simply no update")


func test_settings_default_on_and_keep_other_keys() -> void:
	var path: String = UpdateFixture.temp_dir("settings").path_join("settings.json")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string('{"other": 7}')
	file.close()
	var settings: UpdateSettings = UpdateSettings.new(path)
	check(settings.enabled(), "missing value in existing settings defaults on")
	check_equal(settings.channel(), "stable", "stable by default")
	check(settings.check_on_start(), "check on start defaults on once enabled")
	check(settings.check_due(1000000), "automatic check due by default")
	settings.set_enabled(true)
	settings.set_channel("preview")
	settings.record_check(100, "etag-1")
	var again: UpdateSettings = UpdateSettings.new(path)
	check(again.enabled() and again.channel() == "preview" and again.etag() == "etag-1", "values persist")
	check(not again.check_due(100 + 3600), "not due within 12 h")
	check(again.check_due(100 + 43200), "due after 12 h")
	check_equal(UpdateJsonFile.read(path).get("other"), 7.0, "other settings kept")
	again.set_enabled(false)
	check(not UpdateSettings.new(path).enabled(), "explicit off survives restart")
	check(not again.check_due(1000000), "off suppresses automatic checks")
	again.set_enabled(true)
	check(UpdateSettings.new(path).enabled(), "explicit on survives restart")


func test_settings_new_install_and_startup_note_once() -> void:
	var path: String = UpdateFixture.temp_dir("startup-note").path_join("settings.json")
	var settings: UpdateSettings = UpdateSettings.new(path)
	check(settings.enabled(), "new install defaults on")
	check(settings.take_startup_notice(), "first run displays the explanation")
	check(not settings.take_startup_notice(), "note is shown once in this session")
	check(not UpdateSettings.new(path).take_startup_notice(), "note stays seen after restart")
	settings.defer_checks_until(1000120, 1000000)
	check(not settings.check_due(1000000), "rate limit delays automatic checks")
	check(UpdateSettings.new(path).check_due(1000120), "rate limit expires and persists across restart")
	settings.set_enabled(false)
	check(not settings.take_startup_notice(), "opted-out users get no notice")
	var opted_out: UpdateSettings = UpdateSettings.new(path + ".off")
	opted_out.set_enabled(false)
	check(not opted_out.take_startup_notice(), "off does not consume the unseen notice")
	opted_out.set_enabled(true)
	check(opted_out.take_startup_notice(), "turning on later still explains startup checks")


func test_rate_limit_reset_and_default_backoff() -> void:
	var settings: UpdateSettings = UpdateSettings.new(UpdateFixture.temp_dir("rate-limit").path_join("settings.json"))
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(settings, UpdateStore.new(""), download)
	client.add_child(download)
	client.settings.record_backoff({"status": 403, "headers": {"x-ratelimit-reset": "1000300"}}, 1000000)
	check_equal(settings.retry_until(1000000), 1000300, "GitHub reset timestamp is used")
	client.settings.record_backoff({"status": 429, "headers": {"retry-after": "120", "x-ratelimit-reset": "1000400"}}, 1000000)
	check_equal(settings.retry_until(1000000), 1000400, "both rate limit headers must expire")
	client.settings.record_backoff({"status": 403, "headers": {}}, 1000000)
	check_equal(settings.retry_until(1000000), 1003600, "missing headers wait an hour")
	client.free()


func test_huge_or_invalid_rate_limit_headers_cannot_lock_out_manual_checks() -> void:
	var path: String = UpdateFixture.temp_dir("bounded-rate-limit").path_join("settings.json")
	var settings: UpdateSettings = UpdateSettings.new(path)
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(settings, UpdateStore.new(""), download)
	client.add_child(download)
	for headers: Dictionary in [{"retry-after": "3153600000"},
			{"x-ratelimit-reset": "999999999999999999999999999999"},
			{"retry-after": "120oops", "x-ratelimit-reset": "999999"},
			{"retry-after": "-7", "x-ratelimit-reset": "-8"}]:
		client.settings.record_backoff({"status": 429, "headers": headers}, 1000000)
		check_equal(settings.retry_until(1000000), 1003600, "backoff is at most an hour: " + str(headers))
		check_equal(UpdateSettings.new(path).retry_until(1003601), 0, "persisted backoff expires after the cap")
	client.settings.record_backoff({"status": 429, "headers": {"retry-after": "00000120"}}, 1000000)
	check_equal(settings.retry_until(1000000), 1000120, "leading zeros retain ordinary delays")
	client.free()


func test_existing_excessive_saved_backoff_is_repaired_once() -> void:
	var path: String = UpdateFixture.temp_dir("old-rate-limit").path_join("settings.json")
	UpdateJsonFile.write(path, {"updates": {"retry_until": 3154600000}})
	var settings: UpdateSettings = UpdateSettings.new(path)
	check_equal(settings.retry_until(1000000), 1003600, "legacy excessive deadline is capped on load")
	check_equal(UpdateData.integer(UpdateData.dict(UpdateJsonFile.read(path)["updates"])["retry_until"]), 1003600,
		"repaired deadline is persisted instead of sliding on restart")
	check_equal(UpdateSettings.new(path).retry_until(1003601), 0, "restart after the repaired cap can check again")


func _pending_client(name: String, installed: String) -> UpdateClient:
	var settings: UpdateSettings = UpdateSettings.new(UpdateFixture.temp_dir(name).path_join("settings.json"))
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(settings, UpdateStore.new(""), download)
	client.add_child(download)
	client.installed_version = installed
	return client


func test_pending_update_is_not_hidden_by_the_spacing() -> void:
	var client: UpdateClient = _pending_client("pending-spacing", "0.3.6")
	var settings: UpdateSettings = client.settings
	var now: int = 1000000
	settings.record_check(now - 3600, "")
	check(UpdateNotice.spacing_skips(client.settings, client.installed_version, false, now), "nothing pending: an hour-old check still skips")
	check(not UpdateNotice.spacing_skips(client.settings, client.installed_version, true, now), "a manual check never skips")
	settings.set_available_version("0.3.7")
	check_equal(UpdateSettings.new(settings._path).available_version(), "0.3.7", "the hit is remembered")
	check(not UpdateNotice.spacing_skips(client.settings, client.installed_version, false, now), "a newer remembered version checks again inside the spacing")
	client.installed_version = "0.3.7"
	check(UpdateNotice.spacing_skips(client.settings, client.installed_version, false, now), "installed equals the remembered version: back to the spacing")
	client.installed_version = "0.3.8"
	check(UpdateNotice.spacing_skips(client.settings, client.installed_version, false, now), "installed is newer: back to the spacing")
	client.installed_version = "0.3.6"
	settings.set_available_version("")
	check(UpdateNotice.spacing_skips(client.settings, client.installed_version, false, now), "cleared: back to the spacing")
	settings.set_available_version("junk")
	check(UpdateNotice.spacing_skips(client.settings, client.installed_version, false, now), "a malformed remembered version never forces a check")
	client.free()


func test_dismissed_version_still_wins_over_a_pending_check() -> void:
	var client: UpdateClient = _pending_client("pending-dismissed", "0.3.6")
	client.settings.set_available_version("0.3.7")
	client.settings.set_dismissed_version("0.3.7")
	check(client.settings.update_pending("0.3.6"), "the check still runs")
	check_equal(client.settings.dismissed_version(), "0.3.7", "but No keeps the question quiet for that version")
	client.free()


func test_release_notes_fall_back_to_the_listing_body() -> void:
	var client: UpdateClient = _pending_client("notes-fallback", "0.3.6")
	client.candidate = {"notes": "Body from the listing"}
	client.manifest = {"notes": ""}
	check_equal(client.release_notes(), "Body from the listing", "empty manifest notes use the release body")
	client.manifest = {"notes": "  \n"}
	check_equal(client.release_notes(), "Body from the listing", "blank manifest notes use the release body")
	client.manifest = {"notes": "From the manifest"}
	check_equal(client.release_notes(), "From the manifest", "manifest notes win when present")
	client.manifest = {"notes": ""}
	client.candidate = {"notes": "x".repeat(5000)}
	check_equal(client.release_notes().length(), 2000, "trimmed as before")
	client.free()


func test_failed_startup_check_says_one_quiet_line() -> void:
	check_equal(UpdateNotice.FAILED_TEXT, "Could not check for updates right now.", "the one quiet line")


func test_network_error_hides_server_codes_from_players() -> void:
	var work: String = UpdateFixture.temp_dir("plain-network-error")
	var client: UpdateClient = UpdateClient.new(UpdateSettings.new(work.path_join("settings.json")), UpdateStore.new(work), UpdateDownload.new())
	var result: Dictionary = client._network_fail({"headers": {}, "error": "the server answered 404"})
	check_equal(str(result["error"]), "Could not reach the update server.", "no server code in the player message")
	result = client._network_fail({"headers": {}, "error": "The saved download could not be read. Please try again."})
	check_contains(str(result["error"]), "saved download", "local file failures stay clear")
	result = client._network_fail({"headers": {}, "error": "archive rename failed: Error 5"})
	check_equal(str(result["error"]), "The saved download could not be prepared. Please try again.", "placement failure is local and plain")
	result = client._network_fail({"headers": {}, "cancelled": true})
	check_contains(str(result["error"]), "cancelled", "cancel stays a cancellation")
	client.download.free()
	client.free()

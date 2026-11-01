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


func test_settings_default_off_and_keep_other_keys() -> void:
	var path: String = UpdateFixture.temp_dir("settings").path_join("settings.json")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string('{"other": 7}')
	file.close()
	var settings: UpdateSettings = UpdateSettings.new(path)
	check(not settings.enabled(), "off by default")
	check_equal(settings.channel(), "stable", "stable by default")
	check(settings.check_on_start(), "check on start defaults on once enabled")
	check(not settings.check_due(1000000), "no check is due while off")
	settings.set_enabled(true)
	settings.set_channel("preview")
	settings.record_check(100, "etag-1")
	var again: UpdateSettings = UpdateSettings.new(path)
	check(again.enabled() and again.channel() == "preview" and again.etag() == "etag-1", "values persist")
	check(not again.check_due(100 + 3600), "not due within 12 h")
	check(again.check_due(100 + 43200), "due after 12 h")
	check_equal(UpdateJsonFile.read(path).get("other"), 7.0, "other settings kept")

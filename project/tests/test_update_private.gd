extends TestCase
## The private test channel: its settings, listing, manifest rules, confirmations and the token's containment.
## Every credential here is a dummy string; no real token exists in this repository.

const REPO: String = "example-owner/example-private-repo"
const TOKEN: String = "dummy_test_token_0123456789abcdef"


func _settings(name: String) -> UpdateSettings:
	return UpdateSettings.new(UpdateFixture.temp_dir(name).path_join("settings.json"))


func _kit_entry(tag: String, published: String = "2026-11-12T10:00:00Z", draft: bool = false) -> Dictionary:
	var base: String = "https://api.github.com/repos/%s/releases/assets" % REPO
	return {
		"tag_name": tag, "draft": draft, "prerelease": true, "published_at": published, "body": "notes " + tag,
		"assets": [
			{"name": "update-manifest.json", "url": base + "/1", "browser_download_url": "https://github.com/x/y/" + tag},
			{"name": "kit.zip", "url": base + "/2"},
		],
	}


func test_repo_and_token_shapes() -> void:
	for good: String in ["owner/name", "a-b_c.d/e.f-g_h", "x/y"]:
		check(UpdateRules.is_repo_slug(good), "repo ok: " + good)
	for bad: String in ["", "owner", "a/b/c", "/name", "owner/", "../x", "a/..", "-a/b", "a b/c", "a/b?x=1", "a@b/c", "a/b\n"]:
		check(not UpdateRules.is_repo_slug(bad), "repo refused: " + bad.c_escape())
	check(UpdateRules.is_token(TOKEN), "dummy token shape")
	for bad: String in ["", "short", TOKEN + " x", TOKEN + "\n", "a".repeat(300), TOKEN + "/", TOKEN + ":"]:
		check(not UpdateRules.is_token(bad), "token refused: " + bad.left(30).c_escape())


func test_token_goes_only_to_the_api_host() -> void:
	check(UpdateRules.token_allowed("https://api.github.com/repos/a/b/releases"), "api host")
	check(not UpdateRules.token_allowed("https://github.com/a/b"), "other github host")
	check(not UpdateRules.token_allowed("https://objects.githubusercontent.com/x"), "download host")
	check(not UpdateRules.token_allowed("http://api.github.com/x"), "never over plain http")
	check(not UpdateRules.token_allowed("https://api.github.com.evil.example/x"), "lookalike host")
	check(not UpdateRules.token_allowed("http://127.0.0.1:9/x"), "loopback refused by default")
	check(UpdateRules.token_allowed("http://127.0.0.1:9/x", true), "loopback only when a test allows it")
	check(UpdateRules.origin_of("https://api.github.com/a") != UpdateRules.origin_of("https://objects.githubusercontent.com/a"),
		"a redirect to another host is another origin")
	check_equal(UpdateRules.origin_of("http://127.0.0.1:81/a"), "http://127.0.0.1:81", "origin keeps the port")
	check(UpdateRules.origin_of("http://127.0.0.1:81/a") != UpdateRules.origin_of("http://127.0.0.1:82/a"), "port is part of the origin")


func test_redact_removes_every_occurrence() -> void:
	check_equal(UpdateRules.redact("a %s b %s" % [TOKEN, TOKEN], TOKEN), "a [token removed] b [token removed]", "all replaced")
	check_equal(UpdateRules.redact("nothing", ""), "nothing", "no secret, no change")


func test_private_channel_needs_repo_and_token() -> void:
	var settings: UpdateSettings = _settings("private-settings")
	check(not settings.set_channel("private"), "refused without access")
	check_equal(settings.channel(), "stable", "still stable")
	check(not settings.set_private_access(REPO, "short"), "bad token refused")
	check(not settings.set_private_access("not a repo", TOKEN), "bad repo refused")
	check(not settings.private_ready() and settings.private_token().is_empty() and settings.private_repo().is_empty(),
		"a refused save stores nothing")
	check(settings.set_private_access("  " + REPO + " ", " " + TOKEN + "\n"), "valid access saved (trimmed)")
	check(settings.private_ready(), "ready")
	check(settings.set_channel("private"), "selectable once both are saved")
	var again: UpdateSettings = UpdateSettings.new(settings._path)
	check_equal(again.channel(), "private", "channel persists")
	check_equal(again.private_repo(), REPO, "repo persists")
	check_equal(again.private_token(), TOKEN, "token persists in the settings file only")
	check(again.clear_private_access(), "access removed")
	check_equal(again.channel(), "stable", "removing the access leaves the private channel")
	check(again.private_token().is_empty() and again.private_repo().is_empty(), "both forgotten")
	check(not FileAccess.get_file_as_string(settings._path).contains(TOKEN), "the file no longer holds the token")


func test_hand_edited_settings_cannot_select_private() -> void:
	var path: String = UpdateFixture.temp_dir("private-edited").path_join("settings.json")
	UpdateJsonFile.write(path, {"updates": {"channel": "private", "private_token": "bad token", "private_repo": REPO}})
	var settings: UpdateSettings = UpdateSettings.new(path)
	check_equal(settings.channel(), "stable", "private without a valid token falls back to stable")
	check(settings.private_token().is_empty(), "a malformed token is not used")


func test_other_settings_survive_access_changes() -> void:
	var path: String = UpdateFixture.temp_dir("private-keep").path_join("settings.json")
	UpdateJsonFile.write(path, {"other": 7, "updates": {"proxy": "h:1"}})
	var settings: UpdateSettings = UpdateSettings.new(path)
	settings.set_private_access(REPO, TOKEN)
	settings.clear_private_access()
	check_equal(UpdateJsonFile.read(path).get("other"), 7.0, "other settings kept")
	check_equal(settings.proxy(), "h:1", "other updates keys kept")


func test_private_listing_only_kits_newest_first() -> void:
	var entries: Array = [
		_kit_entry("v0.9.9", "2026-11-19T10:00:00Z"),
		_kit_entry("kit-0.9.9", "2026-11-19T11:00:00Z", true),
		_kit_entry("kit-bad"),
		_kit_entry("kit-v0.4.0"),
		_kit_entry("kit-0.3.3-kit.1", "2026-11-10T10:00:00Z"),
		_kit_entry("kit-0.3.3-kit.10", "2026-11-12T10:00:00Z"),
		_kit_entry("kit-0.3.3-kit.2", "2026-11-11T10:00:00Z"),
		_kit_entry("kit-0.3.3-kit.2", "2026-11-13T10:00:00Z"),
	]
	var chosen: Dictionary = UpdateFeed.choose_private(JSON.stringify(entries), "0.3.3")
	check(UpdateData.flag(chosen["ok"]), "listing parsed")
	var tags: Array[String] = []
	for kit: Variant in UpdateData.list(chosen["kits"]):
		tags.append(str(UpdateData.dict(kit)["tag"]))
	check_equal(tags, ["kit-0.3.3-kit.10", "kit-0.3.3-kit.2", "kit-0.3.3-kit.1"] as Array[String],
		"non-kit tags, drafts, bad versions and repeated tags dropped; numeric order of the suffix")
	var newest: Dictionary = UpdateData.dict(UpdateData.list(chosen["kits"])[0])
	check_equal(newest["folder"], "kit-0.3.3-kit.10", "a kit installs into a folder named by its tag")
	check_equal(newest["manifest_url"], "https://api.github.com/repos/%s/releases/assets/1" % REPO, "API asset url, not the browser url")
	check(UpdateData.flag(newest["private"]) and UpdateData.flag(newest["older"]), "private, and older than the plain 0.3.3 it is a pre-release of")


func test_private_listing_flags_older_kits_and_rejects_bad_assets() -> void:
	var chosen: Dictionary = UpdateFeed.choose_private(JSON.stringify([_kit_entry("kit-0.3.0-kit.1")]), "0.3.1")
	check(UpdateData.flag(UpdateData.dict(UpdateData.list(chosen["kits"])[0])["older"]), "older than the installed version")
	chosen = UpdateFeed.choose_private(JSON.stringify([_kit_entry("kit-0.4.0-kit.1")]), "0.3.1")
	check(not UpdateData.flag(UpdateData.dict(UpdateData.list(chosen["kits"])[0])["older"]), "newer than the installed version")
	var foreign: Dictionary = _kit_entry("kit-0.4.0-kit.1")
	UpdateData.dict(UpdateData.list(foreign["assets"])[1])["url"] = "https://evil.example/x"
	check(UpdateData.list(UpdateFeed.choose_private(JSON.stringify([foreign]), "0.3.1")["kits"]).is_empty(), "asset on another host: kit dropped")
	var bare: Dictionary = _kit_entry("kit-0.4.0-kit.1")
	UpdateData.list(bare["assets"]).remove_at(0)
	check(UpdateData.list(UpdateFeed.choose_private(JSON.stringify([bare]), "0.3.1")["kits"]).is_empty(), "no manifest: kit dropped")
	check(not UpdateData.flag(UpdateFeed.choose_private("{}", "0.3.1")["ok"]), "non-array listing refused")
	check(UpdateData.list(UpdateFeed.choose_private("[]", "0.3.1")["kits"]).is_empty(), "empty listing is simply no kit")


func _kit_manifest(version: String, channel: String, tag: String) -> Dictionary:
	var tree: Dictionary = UpdateFixture.files()
	var zip: String = UpdateFixture.temp_dir("kit-manifest").path_join(UpdateFixture.ARCHIVE)
	UpdateFixture.write_zip(zip, tree)
	var data: Dictionary = UpdateFixture.manifest(tree, zip, version, channel)
	data["tag"] = tag
	return data


func test_kit_manifest_rules() -> void:
	var good: Dictionary = _kit_manifest("0.3.3-kit.2", "private", "kit-0.3.3-kit.2")
	check(UpdateData.flag(UpdateManifest.parse(JSON.stringify(good), "kit-0.3.3-kit.2", "private")["ok"]), "kit manifest accepted")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(good), "kit-0.3.3-kit.2", "stable")["ok"]),
		"a kit manifest is not accepted on a public channel")
	var public: Dictionary = _kit_manifest("0.3.3", "stable", "v0.3.3")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(public), "v0.3.3", "private")["ok"]),
		"a public manifest is not accepted as a kit")
	var mixed: Dictionary = _kit_manifest("0.3.3-kit.2", "stable", "kit-0.3.3-kit.2")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(mixed))["ok"]), "kit tag with a public channel refused")
	mixed = _kit_manifest("0.3.3-kit.2", "private", "v0.3.3-kit.2")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(mixed))["ok"]), "private channel with a public tag refused")
	var wrong: Dictionary = _kit_manifest("0.3.4-kit.2", "private", "kit-0.3.3-kit.2")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(wrong))["ok"]), "tag and version must agree")
	check(not UpdateData.flag(UpdateManifest.parse(JSON.stringify(good), "kit-0.3.3-kit.3", "private")["ok"]), "tag must match the listing")


func test_confirmation_rules() -> void:
	var older: Dictionary = {"private": true, "version": "0.3.0-kit.1"}
	var newer: Dictionary = {"private": true, "version": "0.4.0-kit.1"}
	var public: Dictionary = {"version": "0.4.0"}
	check_contains(UpdateGuard.confirm_reason(older, "0.3.1", false), "older", "an older kit asks")
	check_equal(UpdateGuard.confirm_reason(newer, "0.3.1", false), "", "a newer kit does not ask")
	check_equal(UpdateGuard.confirm_reason(newer, "0.3.1", true), "", "a newer kit over a kit does not ask")
	check_contains(UpdateGuard.confirm_reason(public, "0.3.1", true), "leaves the private channel", "a public build over a kit asks")
	check_equal(UpdateGuard.confirm_reason(public, "0.3.1", false), "", "a public build over a public build does not ask")
	check_equal(UpdateGuard.confirm_reason({}, "0.3.1", true), "", "no candidate, no question")
	check_contains(UpdateGuard.leave_reason(true), "Leave the private channel", "leaving while on a kit asks")
	check_equal(UpdateGuard.leave_reason(false), "", "leaving without a kit does not ask")


func test_client_asks_once_and_knows_when_it_is_on_a_kit() -> void:
	var store: UpdateStore = UpdateStore.new(UpdateFixture.temp_dir("private-client").path_join("updates"))
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(_settings("private-client-settings"), store, download)
	client.add_child(download)
	client.installed_version = "0.3.1"
	check(not client.on_kit(), "no kit yet")
	check_equal(client.leave_reason(), "", "nothing to leave")
	client.candidate = {"private": true, "version": "0.3.0-kit.1", "folder": "kit-0.3.0-kit.1"}
	client.manifest = {"version": "0.3.0-kit.1"}
	check(client.confirm_reason() != "", "an older kit asks")
	check_equal(client.folder_name(), "kit-0.3.0-kit.1", "kit folder is the tag")
	var blocked: Dictionary = await client.fetch_and_stage()
	check(not UpdateData.flag(blocked["ok"]) and blocked.has("confirm"), "download refused until the player says yes")
	var blocked_install: Dictionary = client.activate()
	check(blocked_install.has("confirm"), "install refused until the player says yes")
	client.running_folder = "kit-0.4.0-kit.1"
	check(client.on_kit(), "running a kit folder counts")
	check(client.leave_reason() != "", "leaving then asks")
	client.free()


func test_status_and_errors_never_carry_the_token() -> void:
	var settings: UpdateSettings = _settings("private-redact")
	settings.set_private_access(REPO, TOKEN)
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(settings, UpdateStore.new(""), download)
	client.add_child(download)
	var said: Array[String] = []
	client.status_changed.connect(func(text: String) -> void: said.append(text))
	var failed: Dictionary = client._fail("the server said %s about it" % TOKEN)
	check(not str(failed["error"]).contains(TOKEN), "error text redacted")
	check(said.size() == 1 and not said[0].contains(TOKEN), "status line redacted")
	client._say("again " + TOKEN)
	check(said.size() == 2 and not said[1].contains(TOKEN), "any status line redacted")
	client.free()


func test_access_box_hides_the_token_and_clears_the_field() -> void:
	var settings: UpdateSettings = _settings("private-box")
	var box: PrivateAccessBox = PrivateAccessBox.new(settings)
	box._ready()
	check(box._token.secret, "the token field hides what is typed")
	box._repo.text = REPO
	box._token.text = "bad-input-text"
	box._on_save()
	check(box._token.text.is_empty(), "the field is emptied even when the save is refused")
	check(not settings.private_ready() and not box._status.text.contains("bad-input-text"), "nothing saved, the input is not echoed")
	box._repo.text = REPO
	box._token.text = TOKEN
	box._on_save()
	check(settings.private_ready() and box._token.text.is_empty(), "saved and the field emptied")
	check(not box._status.text.contains(TOKEN) and not box._token.placeholder_text.contains(TOKEN), "the saved token is never shown")
	box.free()

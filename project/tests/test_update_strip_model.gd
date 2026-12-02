extends TestCase
## What the always-visible update strip says in every state, and the dates it prints.


func _base() -> Dictionary:
	return {"enabled": true, "phase": "idle", "failure": "", "progress": -1.0, "version": "", "channel": "stable",
		"last_check": 0, "offset_minutes": 0, "can_install": false}


func _describe(changes: Dictionary) -> Dictionary:
	var snapshot: Dictionary = _base()
	for key: String in changes:
		snapshot[key] = changes[key]
	return UpdateStripModel.describe(snapshot)


func test_checks_on_and_nothing_known_shows_no_strip() -> void:
	check(not UpdateData.flag(_describe({})["visible"]), "nothing to say: hidden")


func test_available_offers_update_and_notes() -> void:
	var state: Dictionary = _describe({"version": "0.1.38"})
	check(UpdateData.flag(state["visible"]), "visible")
	check_equal(state["kind"], UpdateStripModel.KIND_AVAILABLE, "kind")
	check_equal(state["text"], "Update available: 0.1.38", "text")
	check_equal(state["actions"], ["update", "notes"], "buttons")


func test_the_chosen_channel_is_named_when_it_is_not_stable() -> void:
	check_contains(str(_describe({"version": "0.1.39-preview.1", "channel": "preview"})["text"]), "Preview channel", "preview named")
	check(not str(_describe({"version": "0.1.38"})["text"]).contains("channel"), "stable is the default and not named")


func test_downloading_shows_progress_and_cancel() -> void:
	var state: Dictionary = _describe({"phase": "downloading", "version": "0.1.38", "progress": 0.42})
	check_equal(state["kind"], UpdateStripModel.KIND_DOWNLOADING, "kind")
	check_contains(str(state["text"]), "42%", "percent")
	check_equal(state["actions"], ["cancel"], "only Cancel")
	check_equal(UpdateData.number(state["progress"]), 0.42, "bar value")
	check_equal(_describe({"phase": "installing", "version": "0.1.38"})["actions"], [], "installing offers nothing")


func test_failure_shows_the_reason_and_retry_and_wins_over_available() -> void:
	var state: Dictionary = _describe({"failure": "Update failed: no space", "version": "0.1.38"})
	check_equal(state["kind"], UpdateStripModel.KIND_FAILED, "kind")
	check_equal(state["text"], "Update failed: no space", "reason")
	check_equal(state["actions"], ["retry"], "Retry")


func test_checks_off_shows_the_last_result_with_its_date_and_check_now() -> void:
	var stamp: int = 1796052000
	var none: Dictionary = _describe({"enabled": false, "last_check": stamp})
	check(UpdateData.flag(none["visible"]), "always visible with checks off")
	check_equal(none["actions"], ["check"], "Check now")
	check_contains(str(none["text"]), "No update known - last checked 30 Nov 2026", "date")
	var never: Dictionary = _describe({"enabled": false})
	check_contains(str(never["text"]), "never checked", "never checked")
	var known: Dictionary = _describe({"enabled": false, "version": "0.1.38", "last_check": stamp})
	check_equal(known["kind"], UpdateStripModel.KIND_OFF, "grey strip while checks are off (v7 off)")
	check_equal(known["actions"], ["check", "update", "notes"], "v7 off: Check now, Update now, What is new")
	check_contains(str(known["text"]), "Update available: 0.1.38", "update still named")
	check_contains(str(known["text"]), "(automatic checks are off)", "says checks are off")
	check_contains(str(none["text"]), "(automatic checks are off)", "says checks are off with nothing known")
	var loaded: Dictionary = _describe({"enabled": false, "version": "0.1.38", "last_check": stamp, "can_install": true})
	check_equal(loaded["actions"], ["check", "update", "notes"], "the same buttons once the update is loaded")


func test_dates_and_release_stamp() -> void:
	check_equal(UpdateStripModel.date_text(1796052000, 0), "30 Nov 2026", "date only")
	check_equal(UpdateStripModel.date_text(1796052000, 60, true), "30 Nov 2026 16:20", "local offset and time")
	var listing: String = JSON.stringify([
		{"tag_name": "v0.3.9", "published_at": "2026-12-01T10:00:00Z"},
		{"tag_name": "v0.3.8", "published_at": "2026-11-27T10:00:00Z", "draft": false}])
	var stamp: int = UpdateStripModel.release_stamp(listing, "0.3.8")
	check_equal(UpdateStripModel.date_text(stamp, 0), "27 Nov 2026", "release date of the installed version")
	check_equal(UpdateStripModel.release_stamp(listing, "0.3.1"), 0, "unknown version has no date")
	check_equal(UpdateStripModel.release_stamp("not json", "0.3.8"), 0, "bad cache has no date")


func test_header_texts() -> void:
	var version: String = ServiceProtocol.client_version()
	check_equal(AboutText.game_title({"game_release": "0.3.8"}), "Game 0.3.8", "top line")
	check_equal(AboutText.game_title({}), AboutText.TITLE, "unknown game keeps the product name")
	check_equal(AboutText.subtitle("27 Nov 2026"), "Launcher %s · game build released 27 Nov 2026" % version, "second line")
	check_equal(AboutText.subtitle(""), "Launcher " + version, "no date, no claim")


func test_verifying_hides_download_progress_and_keeps_cancel() -> void:
	var state: Dictionary = _describe({"phase": "verifying", "version": "0.1.38", "progress": 0.42})
	check_contains(str(state["text"]), "Verifying files", "verification is named")
	check(not str(state["text"]).contains("42%"), "no download percentage")
	check_equal(state["actions"], ["cancel"], "verification can be cancelled")
	check_equal(UpdateData.number(state["progress"]), -1.0, "no download bar")

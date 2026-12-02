extends ManagerTestCase
## Fake transport only: tests never contact Steam.

const SETTINGS: String = "user://test-steam-settings.json"
const CACHE: String = "user://test-steam-cache.json"

class FakeTransport extends WorkshopTransport:
	var requests: Array[PackedStringArray] = []
	var canceled: bool = false

	func request(ids: PackedStringArray) -> void:
		requests.append(ids.duplicate())

	func cancel() -> void:
		canceled = true

	var pages: PackedStringArray = []

	func request_page(id: String) -> void:
		pages.append(id)


func _fresh() -> WorkshopLookup:
	DirAccess.remove_absolute(SETTINGS)
	DirAccess.remove_absolute(CACHE)
	return WorkshopLookup.new(FakeTransport.new(), SETTINGS, CACHE)


func _rows() -> Array[Dictionary]:
	return [{"key": "workshop:123", "name": "Workshop item 123"}]


func test_default_on_acknowledgement_and_off_transport_gate() -> void:
	var lookup: WorkshopLookup = _fresh()
	var fake: FakeTransport = lookup._transport as FakeTransport
	check(lookup.enabled and not lookup.noted, "ships on with a first-run note")
	check(lookup.set_enabled(false, true), "Turn off saved")
	lookup.lookup(_rows(), _names_for_test(), true)
	check_equal(fake.requests.size(), 0, "off blocks at transport seam, including forced refresh")
	check(fake.canceled, "turning off cancels any in-flight request")
	var restart: WorkshopLookup = WorkshopLookup.new(fake, SETTINGS, CACHE)
	check(not restart.enabled and restart.noted, "off and note acknowledgement persist")
	fake.free()


func _names_for_test() -> LayerNames:
	return LayerNames.new(SETTINGS)


func test_cache_write_read_expiry_refresh_and_plain_title_order() -> void:
	var lookup: WorkshopLookup = _fresh()
	var fake: FakeTransport = lookup._transport as FakeTransport
	lookup.clock = func() -> int: return 1000000
	var names: LayerNames = _names_for_test()
	lookup.lookup(_rows(), names)
	check_equal(fake.requests.size(), 1, "missing title requested")
	check_equal(fake.requests[0], PackedStringArray(["123"]), "only item ids reach transport")
	fake.completed.emit(true, ManagerState.rows([{"publishedfileid": "123", "result": 1, "title": "[b]Author STEAMMOD=456[/b]", "time_updated": 1234, "description": "[b]Cached[/b] description"}]))
	names.cached_titles = lookup.titles()
	check_equal(names.display("workshop:123"), "[b]Author STEAMMOD=456[/b]", "title remains plain author text")
	check_equal(names.display("workshop:123", "Modinfo"), "Modinfo", "modinfo beats cached title")
	names.rename("workshop:123", "Mine")
	check_equal(names.display("workshop:123", "Modinfo"), "Mine", "player rename wins")
	names.reset("workshop:123")
	var restart: WorkshopLookup = WorkshopLookup.new(fake, SETTINGS, CACHE)
	restart.clock = func() -> int: return 1000000 + WorkshopLookup.MAX_AGE - 1
	restart.lookup(_rows(), names)
	check_equal(fake.requests.size(), 1, "fresh cache read avoids request")
	check_equal(int(str(ManagerState.object(restart._cache.get("123")).get("time_updated"))), 1234, "update time persisted")
	check_equal(restart.descriptions().get("workshop:123"), "Cached description", "description survives restart")
	restart.clock = func() -> int: return 1000000 + WorkshopLookup.MAX_AGE
	restart.lookup(_rows(), names)
	check_equal(fake.requests.size(), 2, "exactly seven days expires")
	fake.completed.emit(false, ManagerState.rows([]))
	check(restart.failed, "failure produces small note state")
	check_equal(restart.titles().get("123"), "[b]Author STEAMMOD=456[/b]", "offline retains stale title")
	restart.lookup(_rows(), names)
	check_equal(fake.requests.size(), 2, "failure never loops")
	restart.lookup(_rows(), names, true)
	check_equal(fake.requests.size(), 3, "explicit refresh retries once")
	fake.free()


func test_local_names_fetch_update_times_and_off_ignores_late_reply() -> void:
	var lookup: WorkshopLookup = _fresh()
	var fake: FakeTransport = lookup._transport as FakeTransport
	var names: LayerNames = _names_for_test()
	var records: Array[Dictionary] = [{"key": "workshop:1770851727"}, {"key": "workshop:456", "name": "Modinfo"}, {"key": "mods:local"}]
	lookup.lookup(records, names)
	check_equal(fake.requests[0], PackedStringArray(["1770851727", "456"]), "named Workshop rows also need update timestamps; local rows never reach transport")
	fake.completed.emit(true, ManagerState.rows([]))
	lookup.lookup(_rows(), names)
	lookup.set_enabled(false)
	fake.completed.emit(true, ManagerState.rows([{"publishedfileid": "123", "result": 1, "title": "Late"}]))
	check(lookup.titles().is_empty(), "disabled lookup ignores late response")
	fake.free()


func test_note_ok_focus_and_turn_off_setting_in_launch_tab() -> void:
	var discarded: WorkshopLookup = _fresh()
	discarded._transport.free()
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var view: WorkshopNamesView = WorkshopNamesView.new()
	screen.add_child(view)
	var fake: FakeTransport = FakeTransport.new()
	view.bind(model, screen, fake, SETTINGS, CACHE)
	var note: AcceptDialog = screen.get_node("%SteamNamesNote") as AcceptDialog
	check(note.visible, "first-run note visible")
	check_equal(note.get_ok_button().text, "OK", "note has OK action")
	check(note.get_ok_button().has_focus(), "OK receives default focus")
	check_contains(note.dialog_text, "Only Workshop item numbers", "privacy note explains payload")
	note.custom_action.emit("off")
	check(not view.lookup.enabled and view.lookup.noted, "Turn off persists and acknowledges note")
	check(not note.visible, "Turn off closes note")
	check(not (screen.get_node("%SteamNames") as CheckBox).button_pressed, "visible setting reflects off")
	screen.free()
	_finish(model)


func test_removed_or_missing_items_are_not_request_failures() -> void:
	var lookup: WorkshopLookup = _fresh()
	var fake: FakeTransport = lookup._transport as FakeTransport
	var records: Array[Dictionary] = _rows()
	records.append({"key": "workshop:456"})
	lookup.lookup(records, _names_for_test())
	fake.completed.emit(false, ManagerState.rows([]))
	check(lookup.failed, "request failure shows note")
	lookup.lookup(records, _names_for_test(), true)
	fake.completed.emit(true, ManagerState.rows([{"publishedfileid": "123", "result": 9}]))
	check(not lookup.failed, "successful reply clears note even with removed and missing ids")
	check(lookup.titles().is_empty(), "no title entries cached for absent items")
	lookup.lookup(records, _names_for_test())
	check_equal(fake.requests.size(), 2, "absent items are not requested again this session")
	fake.free()


func test_titles_are_cleaned_and_capped_before_caching() -> void:
	var lookup: WorkshopLookup = _fresh()
	var fake: FakeTransport = lookup._transport as FakeTransport
	var records: Array[Dictionary] = _rows()
	records.append({"key": "workshop:456"})
	lookup.lookup(records, _names_for_test())
	fake.completed.emit(true, ManagerState.rows([
		{"publishedfileid": "123", "result": 1, "title": "x".repeat(200)},
		{"publishedfileid": "456", "result": 1, "title": "  Alpha\tBeta\nGamma  "}]))
	check_equal(lookup.titles().get("123"), "x".repeat(80), "long title capped at eighty characters")
	check_equal(lookup.titles().get("456"), "Alpha Beta Gamma", "tabs and newlines replaced with spaces")
	var stored: Dictionary = WorkshopLookup._read(CACHE)
	check_equal(ManagerState.object(stored.get("123")).get("title"), "x".repeat(80), "cleaned title is stored on disk")
	check_equal(ManagerState.object(stored.get("456")).get("title"), "Alpha Beta Gamma", "control characters never enter cache")
	fake.free()


func test_corrupt_cache_is_empty_and_can_be_refilled() -> void:
	var lookup: WorkshopLookup = _fresh()
	var fake: FakeTransport = lookup._transport as FakeTransport
	var file: FileAccess = FileAccess.open(CACHE, FileAccess.WRITE)
	file.store_string("{invalid json")
	file.close()
	lookup = WorkshopLookup.new(fake, SETTINGS, CACHE)
	check(lookup.titles().is_empty(), "corrupt cache safely loads as empty")
	lookup.lookup(_rows(), _names_for_test())
	check_equal(fake.requests.size(), 1, "corrupt cache does not suppress normal lookup")
	fake.completed.emit(true, ManagerState.rows([{"publishedfileid": "123", "result": 1, "title": "Recovered"}]))
	check_equal(lookup.titles().get("123"), "Recovered", "corrupt cache can be replaced")
	fake.free()


func test_off_at_view_startup_and_profile_switch_and_note_seen_on_second_bind() -> void:
	var lookup: WorkshopLookup = _fresh()
	check(lookup.set_enabled(false, true), "off and note_seen persisted")
	lookup._transport.free()
	var response: Dictionary = _response(7)
	response["id"] = 71
	var result: Dictionary = ManagerState.object(response.get("result"))
	var profile: Dictionary = ManagerState.object(result.get("profile"))
	profile["id"] = "other"
	_draft_responses[71] = response
	var after: Array[Dictionary] = []
	_add(after, "profile.load", {"id": "other"}, 71)
	_add(after, "chain.resolve", _resolve_params(), 4)
	var model: ManagerModel = _open(after, true)
	model.records.append_array(_rows())
	for index: int in 2:
		var screen: ManagerScreen = _screen(model)
		var view: WorkshopNamesView = WorkshopNamesView.new()
		screen.add_child(view)
		var fake: FakeTransport = FakeTransport.new()
		view.bind(model, screen, fake, SETTINGS, CACHE)
		check(not (screen.get_node("%SteamNamesNote") as AcceptDialog).visible, "acknowledged note hidden on bind " + str(index))
		check_equal(fake.requests.size(), 0, "off blocks transport during view startup")
		if index == 0:
			model.select_profile("other")
			_pump(model)
			check_equal(str(model.selected.get("id")), "other", "service-backed profile switch completed")
			check_equal(fake.requests.size(), 0, "off blocks transport through profile switch callbacks")
		screen.free()
	_finish(model)


func test_item_request_body_encodes_two_ids() -> void:
	var fields: PackedStringArray = WorkshopTransport._item_fields(PackedStringArray(["123", "a b"]))
	check_equal("&".join(fields), "itemcount=2&publishedfileids%5B0%5D=123&publishedfileids%5B1%5D=a%20b", "item request body")


## Owner 11-30 (fix D): an unlisted item the Web API will not describe (result 9) is named from its public page.
## Stub pages only: no live Steam.
func test_unlisted_item_is_named_from_its_public_page_and_private_ones_are_not_read_again() -> void:
	var lookup: WorkshopLookup = _fresh()
	var fake: FakeTransport = lookup._transport as FakeTransport
	lookup.clock = func() -> int: return 2000000
	var rows: Array[Dictionary] = [{"key": "workshop:3844242299"}, {"key": "workshop:777"}]
	lookup.lookup(rows, _names_for_test())
	fake.completed.emit(true, ManagerState.rows([{"publishedfileid": "3844242299", "result": 9}, {"publishedfileid": "777", "result": 9}]))
	check_equal(fake.pages, PackedStringArray(["3844242299"]), "one page at a time, only after the API gave no title")
	var page: String = "<html><div class=\"workshopItemTitle\">Multiplayer Patch for Remake Clone Wars Holdouts &amp; Crimson Twilight</div></html>"
	fake.page_completed.emit("3844242299", true, page)
	check_equal(str(lookup.titles().get("3844242299", "")), "Multiplayer Patch for Remake Clone Wars Holdouts & Crimson Twilight", "title from the page, unescaped")
	check_equal(fake.pages, PackedStringArray(["3844242299", "777"]), "then the next item")
	fake.page_completed.emit("777", true, "<html><div class=\"error_ctn\">This item is private.</div></html>")
	check(not lookup.titles().has("777"), "a private item's page has no title")
	var names: LayerNames = _names_for_test()
	names.cached_titles = lookup.titles()
	check_equal(names.display("workshop:3844242299"), "Multiplayer Patch for Remake Clone Wars Holdouts & Crimson Twilight", "the row shows it")
	check(OrderListRows.unnamed_hint("workshop:3844242299", names.display("workshop:3844242299")).is_empty(), "no '(no name from Steam)' hint")
	check(not OrderListRows.unnamed_hint("workshop:777", names.display("workshop:777")).is_empty(), "the private one keeps the hint")
	var restart: WorkshopLookup = WorkshopLookup.new(fake, SETTINGS, CACHE)
	restart.clock = func() -> int: return 2000000 + 3600
	restart.lookup(rows, _names_for_test())
	check_equal(fake.requests[fake.requests.size() - 1], PackedStringArray(["3844242299", "777"]), "a page title without a description is retried")
	fake.completed.emit(true, ManagerState.rows([{"publishedfileid": "777", "result": 9}]))
	check_equal(fake.pages.size(), 2, "the private item's page is not read again within 7 days")
	lookup.set_enabled(false, true)
	fake.free()


func test_page_title_parsing_is_plain_text_only() -> void:
	check_equal(WorkshopPage.title("<div class=\"workshopItemTitle\"><b>Bold</b> &lt;x&gt; &#39;q&#39; &#x263A;</div>"), "Bold <x> 'q' \u263a", "tags dropped, entities decoded")
	check_equal(WorkshopPage.title("<div class=\"workshopItemTitle\">" + "A".repeat(500) + "</div>").length(), LayerNames.MAX_LENGTH, "length capped")
	check_equal(WorkshopPage.title("<div class=\"workshopItemTitle\">a&#1;b&#x0;c</div>"), "a b c", "control characters removed")
	check_equal(WorkshopPage.title("<html>no title here</html>"), "", "no block, no title")
	# Review fix: bidi overrides/isolates, zero-width and other format characters, also when entity-encoded.
	var tricky: String = "<div class=\"workshopItemTitle\">Safe&#x202E;txt.exe&#x202C; &#8203;Mod\u2066X\u2069\ufeff&#xAD;</div>"
	check_equal(WorkshopPage.title(tricky), "Safetxt.exe ModX", "format characters dropped after entity decoding")
	check(LayerNames.is_format_character(0x200F) and LayerNames.is_format_character(0xE0041), "Cf ranges")
	check(not LayerNames.is_format_character(0x263A) and not LayerNames.is_format_character(0x41), "visible characters kept")
	check_equal(LayerNames._clean("A\u202eB"), "AB", "API titles are cleaned the same way")
	check_equal(WorkshopPage.title("<div class=\"workshopItemTitle\">never closed"), "", "an unclosed block gives nothing")
	check_equal(WorkshopTransport.page_wait_ms(10000, 10200), 800, "a page right after another waits out the interval")
	check_equal(WorkshopTransport.page_wait_ms(10000, 11500), 0, "later pages go at once")
	check_equal(WorkshopPage.url("3844242299"), "https://steamcommunity.com/sharedfiles/filedetails/?id=3844242299", "only the item number goes out")


func test_legacy_title_cache_fetches_once_and_empty_description_stays_fresh() -> void:
	var discarded: WorkshopLookup = _fresh()
	discarded._transport.free()
	WorkshopLookup._write(CACHE, {"123": {"title": "Old title", "fetched_at": 1000000}})
	var fake: FakeTransport = FakeTransport.new()
	var lookup: WorkshopLookup = WorkshopLookup.new(fake, SETTINGS, CACHE)
	lookup.clock = func() -> int: return 1000001
	lookup.lookup(_rows(), _names_for_test())
	check_equal(fake.requests.size(), 1, "fresh legacy entry without description is fetched")
	fake.completed.emit(true, ManagerState.rows([{"publishedfileid": "123", "result": 1, "title": "Old title", "description": ""}]))
	var entry: Dictionary = ManagerState.object(WorkshopLookup._read(CACHE).get("123"))
	check(entry.has("description"), "empty description is persisted")
	check_equal(entry.get("description"), "", "empty description stays empty")
	var restart: WorkshopLookup = WorkshopLookup.new(fake, SETTINGS, CACHE)
	restart.clock = func() -> int: return 1000002
	restart.lookup(_rows(), _names_for_test())
	check_equal(fake.requests.size(), 1, "fresh empty description does not refetch after restart")
	fake.free()

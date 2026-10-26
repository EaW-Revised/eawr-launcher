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
	fake.completed.emit(true, ManagerState.rows([{"publishedfileid": "123", "result": 1, "title": "[b]Author STEAMMOD=456[/b]", "time_updated": 1234}]))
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


func test_local_names_skip_request_and_off_ignores_late_reply() -> void:
	var lookup: WorkshopLookup = _fresh()
	var fake: FakeTransport = lookup._transport as FakeTransport
	var names: LayerNames = _names_for_test()
	var records: Array[Dictionary] = [{"key": "workshop:1770851727"}, {"key": "workshop:456", "name": "Modinfo"}, {"key": "mods:local"}]
	lookup.lookup(records, names)
	check(fake.requests.is_empty(), "known-chain, modinfo and local rows need no network")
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

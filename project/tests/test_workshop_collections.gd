extends ManagerTestCase
## Synthetic transport and service intents only; no Steam or installed mod files.

const SETTINGS: String = "user://test-collections-settings.json"
const CACHE: String = "user://test-collections-cache.json"

class FakeTransport extends WorkshopTransport:
	var collections: PackedStringArray = []
	var items: Array[PackedStringArray] = []
	func request_collection(id: String) -> void:
		collections.append(id)

	func request(ids: PackedStringArray) -> void:
		items.append(ids)

	func cancel() -> void:
		pass

class CaptureModel extends ManagerModel:
	var sent: Array[Dictionary] = []

	func _send(method: String, params: Dictionary = {}) -> void:
		sent.append({"method": method, "params": params})


func _lookup(fake: FakeTransport) -> WorkshopLookup:
	DirAccess.remove_absolute(SETTINGS)
	DirAccess.remove_absolute(CACHE)
	return WorkshopLookup.new(fake, SETTINGS, CACHE)


func test_update_time_comparison_and_unknown_local_time() -> void:
	var fake: FakeTransport = FakeTransport.new()
	var lookup: WorkshopLookup = _lookup(fake)
	var record: Dictionary = {"key": "workshop:123", "name": "Named locally", "fingerprint": {"time_updated": 100}}
	lookup.lookup(ManagerState.rows([record]), LayerNames.new(SETTINGS))
	fake.completed.emit(true, ManagerState.rows([{"publishedfileid": "123", "result": 1, "title": "Title", "time_updated": 101}]))
	check(lookup.update_available(record), "newer cached Steam timestamp marks named layer")
	record["fingerprint"] = {"time_updated": 101}
	check(not lookup.update_available(record), "equal timestamp is current")
	record["fingerprint"] = {"time_updated": 102}
	check(not lookup.update_available(record), "newer local install is current")
	record.erase("fingerprint")
	check(not lookup.update_available(record), "missing install time never guesses an update")
	var restart: WorkshopLookup = WorkshopLookup.new(fake, SETTINGS, CACHE)
	check(restart.update_available({"key": "workshop:123", "fingerprint": {"time_updated": 100}}), "persisted metadata works offline")
	fake.free()


func test_collection_url_off_gate_cancel_and_error() -> void:
	var fake: FakeTransport = FakeTransport.new()
	var lookup: WorkshopLookup = _lookup(fake)
	var replies: Array[Dictionary] = []
	lookup.collection_ready.connect(func(success: bool, children: Array[Dictionary]) -> void:
		replies.append({"success": success, "children": children}))
	check_equal(WorkshopLookup.collection_id("https://steamcommunity.com/sharedfiles/filedetails/?id=123&x=y"), "123", "Steam URL accepted")
	for value: String in ["", "0", "-1", "123/evil", "https://elsewhere.invalid/?id=123", "123456789012345678901"]:
		check_equal(WorkshopLookup.collection_id(value), "", "invalid collection rejected")
	lookup.set_enabled(false)
	check(not lookup.import_collection("123"), "off blocks collection lookup")
	check(fake.collections.is_empty(), "off sends nothing")
	lookup.set_enabled(true)
	check(lookup.import_collection("123"), "request accepted")
	check(not lookup.import_collection("456"), "second request blocked while pending")
	lookup.lookup(ManagerState.rows([{"key": "workshop:456"}]), LayerNames.new(SETTINGS))
	check(fake.items.is_empty(), "item lookup cannot collide with collection transport")
	lookup.set_enabled(false)
	fake.collection_completed.emit(true, ManagerState.rows([{"publishedfileid": "123", "result": 1, "children": []}]))
	check_equal(replies.size(), 1, "off cancels and ignores late result")
	check_equal(replies[0]["success"], false, "cancel reported")
	lookup.set_enabled(true)
	lookup.import_collection("123")
	fake.collection_completed.emit(false, ManagerState.rows([]))
	check_equal(replies[-1]["success"], false, "network failure is recoverable")
	fake.free()


func test_order_missing_rows_service_save_and_sidecar() -> void:
	var children: Array[Dictionary] = [{"publishedfileid": "333", "sortorder": 2}, {"publishedfileid": "111", "sortorder": 0}, {"publishedfileid": "222", "sortorder": 1}, {"publishedfileid": "111", "sortorder": 3}, {"publishedfileid": "444", "sortorder": 4}]
	var records: Array[Dictionary] = [{"key": "workshop:111", "root": "<fixture>/installed", "state": "installed"}, {"key": "workshop:222", "root": "<fixture>/downloading", "state": "downloading"}, {"key": "workshop:444", "root": "<fixture>/outdated", "state": "needs-update"}]
	var entries: Array[Dictionary] = WorkshopCollectionsView.draft_entries(children, records)
	check_equal(entries.size(), 4, "duplicates do not produce duplicate service layers")
	check_equal(entries[0]["key"], "workshop:111", "collection sort order retained")
	check_equal(entries[1]["key"], "workshop:222", "downloading member retained in order")
	check_equal(entries[2]["key"], "workshop:333", "unknown member retained in order")
	check_equal(entries[1]["root"], "", "unfinished install has no guessed root")
	check_equal(entries[2]["enabled"], false, "unknown member disabled")
	check_equal(entries[3]["enabled"], true, "needs-update is installed and available")
	check_equal(entries[3]["root"], records[2]["root"], "needs-update retains service root")
	var model: CaptureModel = CaptureModel.new(ModsServiceClient.new(1), LayerNames.new(SETTINGS))
	model.profile_id_factory = func() -> String: return "collection-fixture"
	model.profile_lists.state.directory = "user://collection-sidecar-" + str(Time.get_ticks_usec())
	WorkshopCollectionProfile.save(model, "My collection", entries)
	check_equal(model.sent[0]["method"], "profile.save", "existing service save owns profile persistence")
	var params: Dictionary = model.sent[0]["params"]
	var profile: Dictionary = params["profile"]
	var layers: Array[Dictionary] = ManagerState.rows(profile["layers"])
	check_equal(layers.size(), 2, "only discovered installed roots sent to service")
	# The collection's first member is #1 at the top (weakest), its last is the bottom (strongest, stored first).
	check_equal(layers[0]["root"], records[2]["root"], "the collection's last installed member is stored first, the strongest")
	check_equal(layers[1]["root"], records[0]["root"], "root is exactly the service record, the collection's first member last")
	model.profile_lists.saved(profile)
	model.selected = profile
	var restored: Dictionary = model.profile_lists.state.read(profile)
	check_equal(ManagerState.rows(restored["layers"]).size(), 4, "unavailable rows survive saved profile reload")
	var kept: Array[Dictionary] = ManagerState.rows(restored["layers"])
	check_equal([kept[0]["key"], kept[1]["key"], kept[2]["key"], kept[3]["key"]],
		["workshop:444", "workshop:333", "workshop:222", "workshop:111"], "the sidecar keeps the same strongest-first order")
	check(WorkshopCollectionProfile.incomplete(model), "incomplete collection blocks Play")
	model.profile_lists.state.remove(str(profile["id"]))
	check(not WorkshopCollectionProfile.incomplete(model), "removing unavailable entries clears draft block")


func test_collection_transport_response_shape() -> void:
	var transport: WorkshopTransport = WorkshopTransport.new()
	var replies: Array[Dictionary] = []
	transport.collection_completed.connect(func(success: bool, details: Array[Dictionary]) -> void:
		replies.append({"success": success, "details": details}))
	transport._kind = "collection"
	transport._finished(0, 200, [], JSON.stringify({"response": {"collectiondetails": [{"publishedfileid": "123", "result": 1, "children": []}]}}).to_utf8_buffer())
	check_equal(replies[0]["success"], true, "collection response is delivered separately from item metadata")
	transport._finished(0, 200, [], "invalid".to_utf8_buffer())
	check_equal(replies[-1]["success"], false, "malformed Steam response fails safely")
	transport.free()


func _embedded_screen(model: ManagerModel) -> ManagerScreen:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.gui_embed_subwindows = true
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(viewport)
	var screen: ManagerScreen = _screen(model)
	screen.reparent(viewport)
	return screen


func test_collection_dialog_preview_and_setting_gate() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _embedded_screen(model)
	var fake: FakeTransport = FakeTransport.new()
	var lookup: WorkshopLookup = _lookup(fake)
	var view: WorkshopCollectionsView = WorkshopCollectionsView.new()
	screen.add_child(view)
	view.bind(model, screen, lookup)
	screen.menus.trigger(TopMenus.IMPORT_COLLECTION)
	var dialog: ConfirmationDialog = screen.get_node("%CollectionDialog") as ConfirmationDialog
	check(dialog.visible, "collection import opens a preview dialog")
	(screen.get_node("%CollectionURL") as LineEdit).text = "123"
	(screen.get_node("%FetchCollection") as Button).pressed.emit()
	check_equal(fake.collections, PackedStringArray(["123"]), "dialog uses shared transport seam")
	fake.collection_completed.emit(true, ManagerState.rows([{"publishedfileid": "123", "result": 1, "children": [{"publishedfileid": "456", "sortorder": 0}]}]))
	check_contains((screen.get_node("%CollectionPreview") as TextEdit).text, "not installed / unknown", "unknown member is listed explicitly")
	check(not dialog.get_ok_button().disabled, "preview enables saving a draft with missing rows")
	lookup.set_enabled(false)
	check(dialog.get_ok_button().disabled, "off disables dialog confirmation")
	check(screen.menus.is_disabled(TopMenus.IMPORT_COLLECTION), "off disables collection action")
	screen.get_parent().free()
	fake.free()
	_finish(model)


func test_unavailable_and_malformed_collections_show_clear_note() -> void:
	var model: ManagerModel = _open([])
	var screen: ManagerScreen = _embedded_screen(model)
	var fake: FakeTransport = FakeTransport.new()
	var lookup: WorkshopLookup = _lookup(fake)
	var view: WorkshopCollectionsView = WorkshopCollectionsView.new()
	screen.add_child(view)
	view.bind(model, screen, lookup)
	screen.menus.trigger(TopMenus.IMPORT_COLLECTION)
	(screen.get_node("%CollectionURL") as LineEdit).text = "123"
	var dialog: ConfirmationDialog = screen.get_node("%CollectionDialog") as ConfirmationDialog
	var preview: TextEdit = screen.get_node("%CollectionPreview") as TextEdit
	var replies: Array[Dictionary] = [
		{"publishedfileid": "123", "result": 9, "children": []},
		{"publishedfileid": "123", "result": 1, "children": {"not": "an array"}}]
	for reply: Dictionary in replies:
		(screen.get_node("%FetchCollection") as Button).pressed.emit()
		fake.collection_completed.emit(true, ManagerState.rows([reply]))
		check_contains(preview.text, "unavailable", "private or malformed collection has a clear failure note")
		check_contains(preview.text, "No profile was changed", "failure does not alter profiles")
		check(dialog.get_ok_button().disabled, "bad collection cannot be saved")
		check(not view._waiting, "bad reply clears pending state for retry")
	screen.get_parent().free()
	fake.free()
	_finish(model)

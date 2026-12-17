extends ManagerTestCase
## The dialog behind "Get Workshop mods from Steam" and "Get game files from Steam". No network and no SteamCMD.


class NoNetwork extends WorkshopTransport:
	var collections: PackedStringArray = []

	func request_collection(id: String) -> void:
		collections.append(id)

	func request(_ids: PackedStringArray) -> void:
		pass

	func cancel() -> void:
		pass


var _network: NoNetwork
var _view: SteamDownloadsView
var _lookup: WorkshopLookup


func _dialog(model: ManagerModel, screen: ManagerScreen) -> SteamDownloadsView:
	SteamCmdPlaces.delete_all()
	DirAccess.remove_absolute("user://test-steam-lookup.json")
	_network = NoNetwork.new()
	_lookup = WorkshopLookup.new(_network, "user://test-steam-lookup.json", "user://test-steam-cache.json")
	_view = SteamDownloadsView.new()
	screen.add_child(_view)
	_view.bind(model, screen, _lookup)
	_view.folder.text = ProjectSettings.globalize_path("user://EAWR Steam files")
	return _view


func _done(model: ManagerModel, screen: ManagerScreen) -> void:
	screen.free()
	_network.free()
	_finish(model)


func test_start_wants_a_name_and_something_to_fetch() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var view: SteamDownloadsView = _dialog(model, screen)
	var fetched: PackedStringArray = []
	view.setup.fetch = func(url: String, _target: String) -> String:
		fetched.append(url)
		return SteamCmdSetup.OFFLINE
	check_equal(view.start.text, "Get SteamCMD and start", "the first time says that a program is fetched")
	view.press_start()
	check_contains(view.status.text, "account name", "no name")
	view.account.text = "probe_player"
	view.press_start()
	check_contains(view.status.text, "at least one mod", "nothing chosen")
	check(fetched.is_empty() and model.names.setting(SteamDownloadsView.ACCOUNT_KEY) == null, "nothing is fetched or stored until then")
	view.items.text = "https://steamcommunity.com/sharedfiles/filedetails/?id=11"
	view.press_start()
	check_equal(fetched, PackedStringArray([SteamCmdPlaces.archive_url()]), "from Valve")
	check_equal(view.status.text, SteamCmdSetup.OFFLINE, "the reason is shown")
	check(not view.start.disabled and not SteamCmdPlaces.installed(), "and Start can be pressed again")
	check_equal(model.names.setting(SteamDownloadsView.ACCOUNT_KEY), "probe_player", "the name is kept")
	_done(model, screen)


func test_results_name_what_is_missing() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var view: SteamDownloadsView = _dialog(model, screen)
	view.items.text = "11\n22\n"
	view.run.finished.emit("", SteamCmdLog.read("Success. Downloaded item 11 to x\nERROR! Download item 22 failed (Missing decryption key).\n"))
	check_contains(view.status.text, SteamCmdLog.WORDS[SteamCmdLog.Reason.OWNERS_ONLY], "why the second is missing")
	check_contains(view.status.text, "1 of 2 mods arrived", "the count")
	check(view.add_mods.visible and view.new_profile.visible and not view.use_game.visible, "what can be done with them")
	view.run.finished.emit("", SteamCmdLog.read("Success! App '32470' fully installed.\n"))
	check(view.use_game.visible and not view.add_mods.visible, "only the game arrived")
	_done(model, screen)


func test_collection_link_becomes_its_mods() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var view: SteamDownloadsView = _dialog(model, screen)
	_lookup.set_enabled(true)
	view.items.text = "https://steamcommunity.com/sharedfiles/filedetails/?id=77"
	view._ask_collection()
	check_equal(_network.collections, PackedStringArray(["77"]), "asked once")
	view._collection(true, ManagerState.rows([{"publishedfileid": "12", "sortorder": 1}, {"publishedfileid": "11", "sortorder": 0}]))
	check_equal(SteamItemList.from_text(view.items.text), PackedStringArray(["11", "12"]), "in the collection's order, without the link")
	_done(model, screen)


func test_missing_mods_of_the_profile() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var view: SteamDownloadsView = _dialog(model, screen)
	model.records = ManagerState.rows([{"key": "workshop:1", "root": "r", "state": "installed"}])
	model.selected = {"layers": [{"key": "workshop:1"}, {"key": "workshop:2"}, {"key": "local:Mine"}]}
	check_equal(view.missing_ids(), PackedStringArray(["2"]), "only the Workshop mod that is not here")
	var list: FileAccess = FileAccess.open("user://list.acf", FileAccess.WRITE)
	list.store_string('"AppWorkshop" { "appid" "32470" "WorkshopItemDetails" { "1" { "subscribedby" "9" } "3" { "subscribedby" "9" } } }')
	list.close()
	view._pick_list("user://list.acf")
	check_equal(SteamItemList.from_text(view.items.text), PackedStringArray(["3"]), "of the subscribed ones, too")
	check_contains(view.status.text, "2. Not on this computer yet: 1.", "and it says so")
	_done(model, screen)


func test_sign_out_deletes_everything_steamcmd_kept() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var view: SteamDownloadsView = _dialog(model, screen)
	model.names.set_setting(SteamDownloadsView.ACCOUNT_KEY, "probe_player")
	DirAccess.make_dir_recursive_absolute(SteamCmdPlaces.session_dir().path_join("Steam/config"))
	view.press_sign_out()
	check(not DirAccess.dir_exists_absolute(SteamCmdPlaces.root()), "the folder is gone")
	check_equal(model.names.setting(SteamDownloadsView.ACCOUNT_KEY), "", "the name too")
	check_contains(view.status.text, "Signed out", "and it says so")
	_done(model, screen)

extends ManagerTestCase
## Mods in Steam's launch options pick the profile with the same mods in the same order, or make a new one.


## Two Workshop mods beside the Mods-folder ones; `late` is only found by a full look at the disk.
class SteamService extends FakeProfileService:
	var late: bool = false
	var looks: int = 0

	func _answer(method: String, params: Dictionary) -> Dictionary:
		var result: Dictionary = super(method, params)
		if method == "game.find":
			result["mods_folder"] = "/fixture/corruption/Mods"
		elif method == "mods.discover":
			looks += 1
			var records: Array = result["records"]
			for record: Dictionary in records:
				record["root"] = "/fixture/corruption/Mods/" + str(record["name"])
			for id: String in ["11", "22"]:
				if id == "11" or not late or looks > 1:
					records.append({"key": "workshop:" + id, "kind": "workshop", "name": "Mod " + id, "alias": null,
						"root": "/fixture/workshop/" + id, "role": "unknown", "state": "installed", "metadata": {}, "warnings": []})
		elif method == "profile.load":
			for row: Dictionary in result["rows"]:
				if str(row["key"]) in ["workshop:99", "mods:Nowhere"]:
					row["state"] = "missing"
		return result


var _options: SteamOptions = null


func _start(service: SteamService, text: String, preferred: String = "") -> ManagerModel:
	_transport = null
	var client: ModsServiceClient = ModsServiceClient.new(1)
	DirAccess.remove_absolute(NAMES_PATH)
	var names: LayerNames = LayerNames.new(NAMES_PATH)
	if not preferred.is_empty():
		names.remember_launched_profile(preferred)
	var model: ManagerModel = ManagerModel.new(client, names)
	model.profile_lists.state.directory = "user://test-steam-options"
	_options = SteamOptions.new(model, text)
	check(client.start(service), "fake service opens")
	client.poll()
	model.begin()
	_pump(model)
	check(model.loaded and not model.busy, "everything settled")
	return model


func _service() -> SteamService:
	var service: SteamService = SteamService.new()
	service.add_profile("alpha", "Alpha", ["mods:A1"])
	service.add_profile("bravo", "Bravo", ["workshop:22", "workshop:11"])
	service.add_profile("charlie", "Charlie", ["workshop:11", "workshop:22"])
	return service


func _keys(profile: Dictionary) -> Array[String]:
	var keys: Array[String] = []
	for layer: Dictionary in ManagerState.rows(profile.get("layers")):
		keys.append(str(layer.get("key")))
	return keys


func test_the_profile_with_the_same_order_is_selected() -> void:
	var service: SteamService = _service()
	var before: Dictionary = service.store.duplicate(true)
	var model: ManagerModel = _start(service, "STEAMMOD=11|SteamMod=22", "alpha")
	check_equal(str(model.selected.get("id")), "charlie", "same mods, same order")
	check_contains(model.banner, "\"Charlie\"", "the player is told which profile")
	check_contains(model.banner, "Steam launch options", "and why")
	check(model.can_play(), "Play is ready")
	check_equal(service.store, before, "no profile was made or changed")
	model.client.shutdown()


func test_of_two_matches_the_one_played_last_wins() -> void:
	var service: SteamService = _service()
	service.add_profile("delta", "Delta", ["workshop:11", "workshop:22"])
	var model: ManagerModel = _start(service, "STEAMMOD=11|STEAMMOD=22", "delta")
	check_equal(str(model.selected.get("id")), "delta", "the last played match")
	model.client.shutdown()


func test_no_match_makes_one_new_profile_and_the_next_start_finds_it() -> void:
	var service: SteamService = _service()
	var before: Dictionary = service.store.duplicate(true)
	var text: String = "STEAMMOD=22|MODPATH=mods\\b1"
	var model: ManagerModel = _start(service, text)
	var id: String = str(model.selected.get("id"))
	check_equal(str(model.selected.get("name")), "From Steam launch options", "clear name")
	var made: Array[String] = _keys(ManagerState.object(service.store.get(id)))
	check_equal(made, ["workshop:22", "mods:B1"] as Array[String], "the mods in Steam's order")
	check_equal(service.store.size(), before.size() + 1, "one new profile")
	for old: String in before:
		check_equal(service.store[old], before[old], "%s is untouched" % old)
	check_contains(model.banner, "Made the profile", "the player is told")
	model.client.shutdown()
	model = _start(service, text)
	check_equal(str(model.selected.get("id")), id, "the next start finds it")
	check_equal(service.store.size(), before.size() + 1, "and makes no second one")
	model.client.shutdown()


func test_a_taken_name_is_never_overwritten() -> void:
	var service: SteamService = _service()
	service.add_profile("mine", "from steam launch options", ["mods:C1"])
	var model: ManagerModel = _start(service, "MODPATH=/fixture/corruption/Mods/B1/")
	check_equal(str(model.selected.get("name")), "From Steam launch options 2", "a free name")
	var kept: Array[String] = _keys(ManagerState.object(service.store.get("mine")))
	check_equal(kept, ["mods:C1"] as Array[String], "the other profile stays")
	model.client.shutdown()


func test_first_start_without_profiles_skips_the_first_run_card() -> void:
	var service: SteamService = SteamService.new()
	var model: ManagerModel = _start(service, "STEAMMOD=11")
	check_equal(service.store.size(), 1, "made")
	check(not model.first_run, "no first-run card")
	check(model.can_play(), "Play is ready")
	model.client.shutdown()


func test_a_mod_that_is_not_installed_is_named_and_left_out() -> void:
	var service: SteamService = _service()
	var model: ManagerModel = _start(service, "STEAMMOD=11|STEAMMOD=99|MODPATH=Mods\\Nowhere|-odd|STEAMMOD=")
	check_equal(service.looks, 2, "looked at the disk once more first")
	check_equal(_keys(model.selected), ["workshop:11"] as Array[String], "the installed one")
	check_contains(model.banner, "left out: Workshop item 99, Nowhere.", "the others are named")
	model.client.shutdown()


func test_the_next_start_with_a_missing_mod_makes_no_second_profile() -> void:
	var service: SteamService = _service()
	var model: ManagerModel = _start(service, "STEAMMOD=99|STEAMMOD=22")
	var id: String = str(model.selected.get("id"))
	check_contains(model.banner, "Made the profile", "made without the missing mod")
	model.client.shutdown()
	model = _start(service, "STEAMMOD=99|STEAMMOD=22", "alpha")
	check_equal(str(model.selected.get("id")), id, "found again")
	check_equal(service.store.size(), 4, "one new profile in all")
	check_contains(model.banner, "left out: Workshop item 99.", "the missing mod is named again")
	model.client.shutdown()


func test_a_profile_with_all_the_mods_wins_when_one_is_not_installed() -> void:
	var service: SteamService = _service()
	service.add_profile("aaa", "Short", ["workshop:11"])
	service.add_profile("delta", "Delta", ["workshop:11", "workshop:99"])
	var before: Dictionary = service.store.duplicate(true)
	var model: ManagerModel = _start(service, "STEAMMOD=11|STEAMMOD=99", "aaa")
	check_equal(str(model.selected.get("id")), "delta", "all the mods, before the shorter profile played last")
	check_equal(service.store, before, "no profile was made or changed")
	check(not model.banner.contains("left out"), "nothing was left out")
	check_contains(model.download_note(), "Workshop item 99 is not installed", "Play names the missing mod")
	check(not model.can_play(), "and waits for it")
	model.client.shutdown()


func test_a_profile_made_earlier_is_found_after_a_mod_went_away() -> void:
	var service: SteamService = _service()
	service.add_profile("made", "From Steam launch options", ["workshop:22", "mods:Nowhere"])
	var model: ManagerModel = _start(service, "STEAMMOD=22|MODPATH=mods\\nowhere\\", "made")
	check_equal(str(model.selected.get("id")), "made", "the same profile")
	check_equal(service.store.size(), 4, "no second one")
	model.client.shutdown()


func test_a_profile_is_found_when_none_of_its_mods_is_installed() -> void:
	var service: SteamService = _service()
	service.add_profile("gone", "Gone", ["mods:Nowhere", "workshop:99"])
	var model: ManagerModel = _start(service, "MODPATH=Mods/Nowhere|STEAMMOD=99", "alpha")
	check_equal(str(model.selected.get("id")), "gone", "found")
	model.client.shutdown()
	model = _start(service, "STEAMMOD=99|MODPATH=Mods/Nowhere", "alpha")
	check_equal(str(model.selected.get("id")), "alpha", "another order is no match")
	check_equal(service.store.size(), 4, "and nothing is made")
	model.client.shutdown()


func test_nothing_installed_keeps_the_players_profile() -> void:
	var service: SteamService = _service()
	var model: ManagerModel = _start(service, "STEAMMOD=99", "bravo")
	check_equal(str(model.selected.get("id")), "bravo", "selection stays")
	check_equal(service.store.size(), 3, "nothing made")
	check_contains(model.banner, "not installed: Workshop item 99", "the player is told")
	model.client.shutdown()


func test_a_mod_the_kept_list_did_not_know_yet_is_used() -> void:
	var service: SteamService = _service()
	service.late = true
	var model: ManagerModel = _start(service, "STEAMMOD=11|STEAMMOD=22")
	check_equal(str(model.selected.get("id")), "charlie", "found by the second look")
	model.client.shutdown()


func test_a_start_without_mods_changes_nothing() -> void:
	var service: SteamService = _service()
	var model: ManagerModel = _start(service, "", "bravo")
	check_equal(str(model.selected.get("id")), "bravo", "the last played profile")
	check(model.banner.is_empty(), "no message")
	model.client.shutdown()

extends ManagerTestCase
## The "Game files" setting (launch.game_data), the edition in the header and the note about older files.
## Synthetic answers of a service with gamedata.report; no game data.

const STEAM: Dictionary = {"root": "synthetic-game", "kind": "steam", "edition": "steam", "patched": true, "steam_patch": false, "diagnostics": []}
const DISC: Dictionary = {"root": "synthetic-game", "kind": "other", "edition": "disc", "patched": false, "steam_patch": true, "diagnostics": []}


class AnswerTransport extends ServiceTransport:
	var sent: Array[Dictionary] = []
	var lines: PackedStringArray = PackedStringArray()

	func open() -> bool:
		return true

	func send_line(line: String) -> bool:
		var message: Dictionary = ManagerModel.object(JSON.parse_string(line))
		sent.append(message)
		if str(message.get("method")) == "hello":
			answer(message, {"service": "eawr_mods_service", "protocol": {"major": 1, "minor": 19}, "capabilities": ["gamedata.report"]})
		return true

	func read_lines() -> PackedStringArray:
		var ready: PackedStringArray = lines
		lines = PackedStringArray()
		return ready

	func is_open() -> bool:
		return true

	func close() -> void:
		pass

	func answer(message: Dictionary, result: Dictionary) -> void:
		lines.append(JSON.stringify({"id": message["id"], "result": result}))


func _client(transport: AnswerTransport) -> ModsServiceClient:
	var client: ModsServiceClient = ModsServiceClient.new(1)
	check(client.start(transport), "synthetic service opens")
	client.poll()
	return client


func _launch(model: ManagerModel, choice: String) -> void:
	var launch: Dictionary = {"frame_rate_limit": 60}
	if not choice.is_empty():
		launch["game_data"] = choice
	model.selected["launch"] = launch


func _knows_setting(model: ManagerModel) -> void:
	var capabilities: Array = model.client.hello_result["capabilities"]
	capabilities.append(GameFilesModel.METHOD)


func test_launch_flags_write_the_choice_and_ignore_unknown_values() -> void:
	check(not LaunchFlags.build(60, false).has("game_data"), "nothing is sent to a service without the setting")
	check_equal(LaunchFlags.build(60, false, false, "", "installed").get("game_data"), "installed", "as installed clears a stored choice")
	check_equal(LaunchFlags.build(60, false, false, "", "shared").get("game_data"), "shared", "the choice is written")
	check_equal(LaunchFlags.game_data({}), "installed", "absent is as installed")
	check_equal(LaunchFlags.game_data({"game_data": "newer"}), "installed", "an unknown value is as installed")
	check_equal(LaunchFlags.game_data({"game_data": true}), "installed", "a value of another type is as installed")
	check_equal(LaunchFlags.game_data({"game_data": "steam-patch"}), "steam-patch", "a stored choice is read")


func test_header_names_the_edition() -> void:
	check_equal(GameFilesRow.found_text({"kind": "steam"}), "found (steam)", "an older service keeps the old text")
	check_equal(GameFilesRow.found_text(STEAM), "found (Steam)", "the Steam version")
	check_equal(GameFilesRow.found_text(DISC), "found (2007 disc, older game files)", "the disc version")
	check_equal(GameFilesRow.found_text({"edition": "unknown", "patched": true}), "found", "an unknown edition gets no name")


func test_row_is_hidden_and_silent_without_the_capability() -> void:
	var model: ManagerModel = _open([], true)
	_launch(model, "shared")
	var screen: ManagerScreen = _screen(model)
	check(not (screen.get_node("%GameFilesRow") as Control).visible, "no row with an older service")
	check(not (screen.get_node("%GameFilesNote") as Control).visible, "no note either")
	check_equal(screen._game_files.value(), "", "and nothing to send")
	screen.free()
	_finish(model)


func test_row_offers_what_the_game_can_use() -> void:
	var model: ManagerModel = _open([], true)
	_knows_setting(model)
	_launch(model, "")
	model.game = STEAM.duplicate()
	var screen: ManagerScreen = _screen(model)
	var box: OptionButton = screen.get_node("%GameFiles") as OptionButton
	var note: Label = screen.get_node("%GameFilesNote") as Label
	check((screen.get_node("%GameFilesRow") as Control).visible, "the row is there")
	check_equal(screen._game_files.value(), "installed", "default")
	check(not box.is_item_disabled(1) and box.is_item_disabled(2), "a patched game can leave the patch out, and needs no other")
	check(not note.visible, "nothing to say about a patched game as installed")
	model.game = DISC.duplicate()
	model.changed.emit()
	check(box.is_item_disabled(1) and not box.is_item_disabled(2), "an older game can use the Steam patch")
	check_contains(note.text, "Steam players can join", "and is told how to play together")
	model.game["steam_patch"] = false
	model.changed.emit()
	check(box.is_item_disabled(2), "no Steam version, no patch")
	screen.free()
	_finish(model)


func test_saved_choice_that_does_not_work_here_stays_visible() -> void:
	var model: ManagerModel = _open([], true)
	_knows_setting(model)
	_launch(model, "steam-patch")
	model.game = DISC.duplicate()
	model.game["steam_patch"] = false
	var screen: ManagerScreen = _screen(model)
	var box: OptionButton = screen.get_node("%GameFiles") as OptionButton
	check(box.selected == 2 and not box.is_item_disabled(2), "the stored choice is shown")
	check_contains((screen.get_node("%GameFilesNote") as Label).text, "No Steam version", "with the reason it will not start")
	screen.free()
	_finish(model)


func test_direct_start_passes_shared_files_and_refuses_the_steam_patch() -> void:
	var launcher: GameLauncher = GameLauncher.new({"--eawr-game-project": "synthetic game project"})
	var launch: Dictionary = {"frame_rate_limit": 72, "skip_intros": true}
	var profile: Dictionary = {"layers": [{"root": "leaf folder"}], "launch": launch}
	check(not launcher.arguments_for(profile, "game").has("--eawr-shared-files"), "off by default")
	launch["game_data"] = "shared"
	check_equal(launcher.arguments_for(profile, "game"), PackedStringArray(["--path", "synthetic game project", "--", "--eawr-front-end",
		"--eawr-game-root", "game", "--eawr-skip-intros", "--eawr-shared-files", "--eawr-mod-root", "leaf folder"]), "one game flag")
	launch["game_data"] = "steam-patch"
	check(launcher.arguments_for(profile, "game").is_empty(), "the Steam folder is not known here")
	check_contains(launcher.error_message, "EAWR profile launcher", "and the message names the way that works")


func test_report_is_asked_once_per_saved_content() -> void:
	var transport: AnswerTransport = AnswerTransport.new()
	var files: GameFilesModel = GameFilesModel.new(_client(transport))
	var profile: Dictionary = {"id": "one", "layers": [{"key": "mods:Leaf", "root": "leaf"}], "launch": {"frame_rate_limit": null}}
	files.sync(profile, false)
	check_equal(transport.sent.size(), 1, "as installed asks nothing")
	profile["launch"] = {"frame_rate_limit": null, "game_data": "shared"}
	files.sync(profile, true)
	check_equal(transport.sent.size(), 1, "nothing while the launcher is busy")
	files.sync(profile, false)
	files.sync(profile, false)
	check_equal(transport.sent.size(), 2, "one request for the same content")
	check(files.pending, "waiting")
	check_equal(ManagerModel.object(transport.sent[1]["params"]).get("profile"), "one", "for the selected profile")
	transport.answer(transport.sent[1], {"known": true, "older": {"skirmish_maps": 9, "broken_objects": 0}, "total": 3,
		"rows": [{"path": "data/art/maps/a.ted"}, {"path": "data/art/maps/b.ted"}]})
	files.client.poll()
	check(not files.pending and files.known(), "answer read")
	check_equal(files.count("skirmish_maps"), 9, "count")
	check_equal(files.count("absent"), 0, "a missing count is zero")
	check_equal(files.list_text(), "data/art/maps/a.ted\ndata/art/maps/b.ted\nand 1 more", "list with the rest counted")
	profile["layers"] = []
	files.sync(profile, false)
	check_equal(transport.sent.size(), 3, "other mods ask again")
	check(not files.known(), "and the old answer is gone")
	profile["id"] = "two"
	files.sync(profile, false)
	transport.answer(transport.sent[2], {"known": true, "older": {"skirmish_maps": 1}})
	files.client.poll()
	check(files.pending and not files.known(), "a late answer for another profile is ignored")


func test_note_counts_older_files() -> void:
	var model: ManagerModel = _open([], true)
	_knows_setting(model)
	_launch(model, "")
	model.game = STEAM.duplicate()
	var screen: ManagerScreen = _screen(model)
	var row: GameFilesRow = screen._game_files
	row.select({"game_data": "shared"})
	check_contains(row.note_text(), "disc and GOG versions also have", "general text without a report")
	row.model.report = {"known": true, "older": {"skirmish_maps": 9, "planet_maps": 1}}
	check_equal(row.note_text(), "Older versions in use with these mods: 9 skirmish maps, 1 planet map.", "counts by kind")
	row.model.report = {"known": true, "older": {}}
	check_contains(row.note_text(), "comes from a mod", "nothing older")
	row.model.report = {"known": true, "older": {"broken_objects": 2}}
	check_contains(row.note_text(), "2 game objects are missing or double", "objects that a mod loses")
	screen.free()
	_finish(model)

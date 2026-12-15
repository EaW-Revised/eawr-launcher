class_name ManagerTestCase
extends TestCase
## Recorded 1.2 responses; supplemental draft overrides are explicitly marked in replay metadata.

const NAMES_PATH: String = "user://test-layer-names.json"

var _transport: ReplayTransport
var _recorded: Dictionary = {}
var _draft_responses: Dictionary = {}
var _draft_protocol: String = "1.2"


func _assert_blocked(model: ManagerModel, response_id: int) -> void:
	check(not model.can_play(), "launchable false prevents Play")
	for diagnostic: Dictionary in ManagerModel.rows(_result(response_id).get("diagnostics")):
		check_contains(model.problem_copy, str(diagnostic["code"]), "domain code retained in the Copy text")
		check(not model.banner.contains(str(diagnostic["code"])), "no domain code on screen (#98)")
		check_contains(model.banner, PlayerWords.scrub(str(diagnostic["message"]), model), "service explanation retained in player words")
	var screen: ManagerScreen = _screen(model)
	var banner: Label = screen.get_node("%Banner") as Label
	check(banner.visible, "diagnostic banner visible")
	var play: Button = screen.get_node("%Play") as Button
	check(play.disabled, "Play control disabled")
	screen.free()


func _open(after: Array[Dictionary], existing: bool = false, missing: bool = false, resolution: int = 4, bootstrap: Array[Dictionary] = [], settings: String = "") -> ManagerModel:
	var plan: Array[Dictionary] = []
	_add(plan, "hello", {"client": "eawr-launcher", "client_version": "ignored", "protocol": {"major": 1, "min_minor": 1}}, 1)
	_add(plan, "game.find", {}, 13 if missing else 2)
	if bootstrap.is_empty():
		_discovery(plan)
		if existing:
			_list_load(plan, resolution)
		else:
			_add(plan, "profile.list", {}, 9)
	else:
		plan.append_array(bootstrap)
	plan.append_array(after)
	_add(plan, "shutdown", {}, 14)
	var lines: PackedStringArray = PackedStringArray()
	if not _draft_responses.is_empty():
		lines.append(JSON.stringify({"dir": "meta", "msg": {"draft": true, "protocol": _draft_protocol}}))
	for entry: Dictionary in plan:
		lines.append(JSON.stringify(entry))
	_transport = ReplayTransport.new(lines)
	var client: ModsServiceClient = ModsServiceClient.new(1)
	DirAccess.remove_absolute(NAMES_PATH)
	if not settings.is_empty():
		var file: FileAccess = FileAccess.open(NAMES_PATH, FileAccess.WRITE)
		file.store_string(settings)
		file.close()
	var model: ManagerModel = ManagerModel.new(client, LayerNames.new(NAMES_PATH))
	model.profile_lists.state.directory = "user://test-manager-lists-" + Crypto.new().generate_random_bytes(8).hex_encode()
	model.profile_id_factory = func() -> String: return "fixture"
	check(client.start(_transport), "recorded responses open")
	client.poll()
	model.begin()
	_pump(model)
	check(model.loaded, "bootstrap finished")
	check_equal(client.state, ModsServiceClient.State.READY, "service ready")
	return model


func _discovery(plan: Array[Dictionary]) -> void:
	_add(plan, "mods.discover", {}, 3)
	_add(plan, "mods.discover", {"cursor": "<cursor>"}, 15)


func _list_load(plan: Array[Dictionary], resolution: int = 4) -> void:
	_add(plan, "profile.list", {}, 6)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	_add(plan, "chain.resolve", _resolve_params(), resolution)


func _add(plan: Array[Dictionary], method: String, params: Dictionary, response_id: int) -> void:
	if method == "chain.check":
		params["known_chains"] = _resolve_params()["known_chains"]
	if method == "profile.save" and typeof(params.get("profile")) == TYPE_DICTIONARY:
		params["profile"] = LaunchFlags.without_retired(ManagerModel.object(params.get("profile")))
	plan.append({"dir": "c2s", "msg": {"id": response_id, "method": method, "params": params}})
	plan.append({"dir": "s2c", "msg": _response(response_id)})


func _response(id: int) -> Dictionary:
	if _draft_responses.has(id):
		var draft_response: Dictionary = _draft_responses[id]
		return draft_response.duplicate(true)
	if _recorded.is_empty():
		var text: String = FileAccess.get_file_as_string("res://tests/transcripts/model_methods_1_2.jsonl")
		for line: String in text.split("\n"):
			if line.is_empty():
				continue
			var entry: Dictionary = ManagerModel.object(JSON.parse_string(line))
			if str(entry.get("dir")) == "meta":
				check_equal(ManagerModel.object(entry.get("msg")).get("recorded_by"), "eawr_mods_service", "real recording")
			elif str(entry.get("dir")) == "s2c":
				var message: Dictionary = ManagerModel.object(entry.get("msg"))
				_recorded[int(str(message["id"]))] = message
	var response: Dictionary = _recorded[id]
	return response.duplicate(true)


## The recorded discovery (both pages in one) plus a record for the mod the zip added, as a rescan after the add lists it.
func _discovered_with_added(name: String, folder: String) -> void:
	var records: Array = []
	records.append_array(ManagerModel.rows(_result(3).get("records")))
	records.append_array(ManagerModel.rows(_result(15).get("records")))
	records.append({"key": "mods:" + name, "kind": "mods-folder", "name": name, "alias": null, "root": folder, "has_data": true,
		"metadata": {"launch_script_hints": []}, "role": "unknown", "state": "installed", "warnings": [],
		"fingerprint": {"acf_manifest": "", "time_updated": 0, "acf_size": 0, "tree": "", "tree_files": 0, "tree_capped": false}})
	_draft_responses[40] = {"id": 40, "result": {"records": records, "next_cursor": null, "warnings": []}}


## What the launcher sends after a zip was added while the order is unsaved: the service rescans, the saved profile is
## loaded and checked again. The unsaved order stays.
func _rescan_plan(name: String, folder: String) -> Array[Dictionary]:
	_discovered_with_added(name, folder)
	var plan: Array[Dictionary] = []
	_add(plan, "mods.discover", {"walk_trees": false}, 40)
	_add(plan, "profile.load", {"id": "fixture"}, 7)
	_add(plan, "chain.resolve", _resolve_params(), 4)
	return plan


func _result(id: int) -> Dictionary:
	return ManagerModel.object(_response(id).get("result"))


func _profile() -> Dictionary:
	return ManagerModel.object(_result(7).get("profile"))


static func _resolve_params(leaf: String = "mods:Leaf") -> Dictionary:
	return {"leaf": leaf, "known_chains": JSON.parse_string(FileAccess.get_file_as_string("res://data/known-chains.json")), "edges": []}


static func _pump(model: ManagerModel) -> void:
	for index: int in 24:
		model.client.poll()


static func _screen(model: ManagerModel) -> ManagerScreen:
	var scene: PackedScene = load("res://scenes/manager.tscn")
	var screen: ManagerScreen = scene.instantiate() as ManagerScreen
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(screen)
	screen.bind(model)
	return screen


func _finish(model: ManagerModel) -> void:
	var directory: String = model.profile_lists.state.directory
	if DirAccess.dir_exists_absolute(directory):
		for file: String in DirAccess.get_files_at(directory):
			DirAccess.remove_absolute(directory.path_join(file))
		DirAccess.remove_absolute(directory)
	check(not model.busy, "flow finished")
	check_equal(model.client.pending_count(), 0, "no pending requests")
	model.client.shutdown()
	check(_transport.is_finished(), "all requests consumed, including shutdown")
	check(_transport.last_error().is_empty(), "no request mismatches: " + _transport.last_error())


## The list row of the mod at `index` in the draft's layers (0 = highest priority).
static func _layer_row(tree: Tree, index: int) -> TreeItem:
	var row: TreeItem = tree.get_root().get_first_child()
	while row != null:
		if row.get_metadata(0) is int and row.get_metadata(0) == index:
			return row
		row = row.get_next()
	return null


## The first list row whose name or heading text is `text` (a trailing warning mark aside).
static func _named_row(tree: Tree, text: String) -> TreeItem:
	var row: TreeItem = tree.get_root().get_first_child()
	while row != null:
		if row.get_text(LoadOrderTree.COL_NAME).trim_suffix(" ⚠") == text or row.get_text(0) == text or PatchRowLine.name_of(row) == text:
			return row
		row = row.get_next()
	return null


## Switches Advanced mode on (base game rows, every tab) and redraws.
static func _show_advanced(editor: LoadOrderEditor) -> void:
	(editor.owner.get_node("%AdvancedMode") as CheckBox).button_pressed = true

extends ManagerTestCase
## UI request sequences use unchanged response objects extracted from the recorded 1.1 contract.
## Requests are asserted strictly by ReplayTransport; no manager response shape is hand-written.

func test_startup_catalog_uses_capability_and_pages_before_profiles() -> void:
	var hello: Dictionary = _response(1)
	var result: Dictionary = ManagerModel.object(hello.get("result"))
	var capabilities: Array = result.get("capabilities", [])
	capabilities.append("mods.startup")
	result["capabilities"] = capabilities
	hello["result"] = result
	_draft_responses[1] = hello
	var bootstrap: Array[Dictionary] = []
	_add(bootstrap, "mods.startup", {"start": true}, 3)
	_add(bootstrap, "mods.startup", {"cursor": "<cursor>"}, 15)
	_add(bootstrap, "profile.list", {}, 9)
	var model: ManagerModel = _open([], false, false, 4, bootstrap)
	check_equal(model.records.size(), 2, "all completed catalog pages reach the manager")
	check(model.first_run, "profiles still load after the snapshot")
	_finish(model)

func test_recorded_discovery_pages_and_unknown_roles() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "profile.save", {"profile": {"id": ManagerState.BUILTIN_ID, "name": "Unmodded FoC", "layers": [], "separators": []}}, 5)
	_list_load(plan)
	var model: ManagerModel = _open(plan)
	check_equal(model.records.size(), 2, "all catalog pages retained")
	check_equal(str(model.records[0].get("kind")), "mods-folder", "real kind spelling")
	check_equal(model.suggestions().size(), 0, "unknown roles are not guessed playable (Unmodded FoC is built in, not a suggestion)")
	check(model.first_run, "empty recorded profile list opens first run")
	model.skip()
	_pump(model)
	check(not model.first_run, "skip opens main view")
	_finish(model)


func test_missing_game_diagnostics_and_disabled_creation() -> void:
	var model: ManagerModel = _open([], false, true)
	var screen: ManagerScreen = _screen(model)
	var game: Label = screen.get_node("%Game") as Label
	check_contains(game.text, "not found", "missing installation")
	check(not game.text.contains("EAWR-MODS"), "the game line shows the message, not its code (#98)")
	check_contains(str(game.get_meta("copy_text", "")), "EAWR-MODS-SVC-0012", "Copy keeps the recorded diagnostic code")
	var create: Button = screen.get_node("%Create") as Button
	check(create.disabled, "missing game disables creation")
	check((screen.get_node("%NewProfile") as Button).disabled, "and the New profile button")
	check(not model.can_play(), "missing game cannot play")
	screen.free()
	_finish(model)


func test_profile_rows_keep_saved_provenance_and_fixed_bases() -> void:
	var model: ManagerModel = _open([], true)
	check(model.can_play(), "loaded profile validated by resolver")
	check_equal(model.layer_rows, _result(7)["rows"], "saved rows kept exactly")
	var screen: ManagerScreen = _screen(model)
	var layers: Tree = screen.get_node("%Layers") as Tree
	var root: TreeItem = layers.get_root()
	check_equal(root.get_child_count(), 2, "the Mods heading and one saved layer")
	check(not root.get_child(1).get_tooltip_text(LoadOrderTree.COL_NAME).contains("mods:Leaf"), "the tooltip names the mod, not its key (#98)")
	_show_advanced(screen.get_node("%LoadOrder") as LoadOrderEditor)
	root = (screen.get_node("%Layers") as Tree).get_root()
	check_equal(root.get_child(1).get_text(LoadOrderTree.COL_NAME), "Empire at War", "fixed EaW on top")
	check_equal(root.get_child(2).get_text(LoadOrderTree.COL_NAME), "Forces of Corruption", "fixed FoC")
	var fps: SpinBox = screen.get_node("%FPS") as SpinBox
	var use_my_fps: CheckBox = screen.get_node("%UseMyFPS") as CheckBox
	check(use_my_fps.button_pressed, "null selects Use my setting")
	check(not fps.editable, "null does not pretend to be a numeric override")
	screen.free()
	_finish(model)


func test_launch_tab_has_no_mode_or_render_thread_and_ignores_old_values() -> void:
	for setting: String in ["missing", "safe", "separate"]:
		var model: ManagerModel = _open([], true)
		var launch: Dictionary = ManagerModel.object(model.selected.get("launch"))
		if setting == "missing":
			launch.erase("render_thread")
			launch.erase("mode")
		else:
			launch["render_thread"] = setting
		model.selected["launch"] = launch
		var screen: ManagerScreen = _screen(model)
		check(screen.get_node_or_null("%Mode") == null, "no Mode dropdown " + setting)
		check(screen.get_node_or_null("%RenderThread") == null, "no Render thread dropdown " + setting)
		check(screen.get_node_or_null("%RenderWarning") == null, "no render warning " + setting)
		check(not ("_launch_render_thread" in screen) and not ("_launch_mode" in screen), "no stored Mode or Render thread " + setting)
		screen.free()
		_finish(model)

func test_save_launch_revalidates_and_sends_null_default() -> void:
	var profile: Dictionary = _profile()
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": profile}, 5)
	_list_load(plan)
	var model: ManagerModel = _open(plan, true)
	model.save_launch(0, false, true)
	_pump(model)
	check(model.banner.is_empty(), "strict request replay accepted null and saved layers")
	_finish(model)


func test_create_preserves_resolved_layers_and_uses_service_defaults() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": {"id": "fixture", "name": "Fixture", "layers": _result(4)["layers"]}}, 5)
	_list_load(plan)
	var model: ManagerModel = _open(plan)
	model.create([{"name": "Fixture", "leaf": "mods:Leaf"}])
	_pump(model)
	check_equal(model.selected, _profile(), "complete profile comes from service")
	check(model.can_play(), "accepted profile validated for Play")
	_finish(model)


func test_rename_and_copy_validate_before_sending_full_profile() -> void:
	for copy: bool in [false, true]:
		var plan: Array[Dictionary] = []
		var profile: Dictionary = _profile()
		profile["name"] = "Edited"
		_add(plan, "chain.resolve", _resolve_params(), 4)
		_add(plan, "profile.save", {"profile": profile}, 5)
		_list_load(plan)
		var model: ManagerModel = _open(plan, true)
		if copy:
			model.copy_profile("Edited")
		else:
			model.rename_profile("Edited")
		_pump(model)
		check(model.banner.is_empty(), "strict replay proves edit params and validation order")
		_finish(model)


func test_batch_failure_recovers_already_saved_profiles_and_diagnostics() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "profile.save", {"profile": {"id": "fixture", "name": "Fixture", "layers": []}}, 5)
	_add(plan, "chain.resolve", _resolve_params("mods:unknown"), 11)
	_list_load(plan)
	var model: ManagerModel = _open(plan)
	model.create([{"name": "Fixture", "leaf": ""}, {"name": "Blocked", "leaf": "mods:unknown"}])
	_pump(model)
	check_equal(model.user_profiles().size(), 1, "earlier service save remains listed")
	check(model.first_run and model.guide_step == 3, "loaded modded profile continues the guide at play")
	check_contains(model.banner, PlayerWords.NOT_LAUNCHABLE, "diagnostics survive list/load/revalidation")
	check(not model.banner.contains("EAWR-MODS"), "the banner shows no service code (#98)")
	_finish(model)


func test_fog_of_war_off_follows_the_profile_and_is_sent_only_when_on() -> void:
	for on: bool in [false, true]:
		var model: ManagerModel = _open([], true)
		var launch: Dictionary = ManagerModel.object(model.selected.get("launch"))
		check(not launch.has("no_fog"), "a profile without the option has none")
		if on:
			launch["no_fog"] = true
		model.selected["launch"] = launch
		var screen: ManagerScreen = _screen(model)
		var fog: CheckBox = screen.get_node("%NoFog") as CheckBox
		check_equal(fog.button_pressed, on, "checkbox follows the profile's launch.no_fog")
		check_contains(fog.text, "Fog of war: off", "label")
		check_contains(fog.tooltip_text, "Single player only", "tooltip says multiplayer refuses it")
		screen.free()
		_finish(model)


func test_fog_of_war_off_reaches_the_saved_launch() -> void:
	var profile: Dictionary = _profile()
	profile["launch"] = {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72, "no_fog": true}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": profile}, 5)
	_list_load(plan)
	var model: ManagerModel = _open(plan, true)
	model.save_launch(72, false, false, true)
	_pump(model)
	check(not model.banner.contains("EAWR-MODS-SVC"), "the save with launch.no_fog matched the request plan")
	_finish(model)


func test_play_waits_for_resolve_and_service_save() -> void:
	var profile: Dictionary = _profile()
	profile["launch"] = {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": profile}, 5)
	var model: ManagerModel = _open(plan, true)
	var seen: Array[Dictionary] = []
	model.play_requested.connect(func(saved: Dictionary, _root: String) -> void: seen.append(saved))
	model.save_launch(72, true)
	check(seen.is_empty(), "no handoff while resolver/save pending")
	_pump(model)
	check_equal(seen, [_profile()] as Array[Dictionary], "handoff uses service-accepted profile")
	_finish(model)


func test_non_launchable_creation_missing_parent_and_cycle() -> void:
	for response_id: int in [11, 12]:
		var plan: Array[Dictionary] = []
		_add(plan, "chain.resolve", _resolve_params("mods:unknown"), response_id)
		var model: ManagerModel = _open(plan)
		model.create([{"name": "Blocked", "leaf": "mods:unknown"}])
		_pump(model)
		_assert_blocked(model, response_id)
		_finish(model)


func test_non_launchable_saved_chain_blocks_save_and_play() -> void:
	for response_id: int in [11, 12]:
		var plan: Array[Dictionary] = []
		_add(plan, "chain.resolve", _resolve_params(), response_id)
		var model: ManagerModel = _open(plan, true)
		var played: Array[Dictionary] = []
		model.play_requested.connect(func(profile: Dictionary, _root: String) -> void: played.append(profile))
		model.save_launch(0, true)
		_pump(model)
		_assert_blocked(model, response_id)
		model.save_launch(0, true)
		check(played.is_empty(), "non-launchable profile never emits Play")
		check_contains(model.banner, PlayerWords.NOT_LAUNCHABLE, "Play keeps resolver diagnostics")
		check_contains(model.problem_copy, "EAWR-MODS-", "Copy keeps the resolver codes")
		check(not model.banner.contains("EAWR-MODS") and not model.banner.contains("chain.resolve"), "no code or method in the banner (#98)")
		_finish(model)


func test_loaded_non_launchable_profile_cannot_play() -> void:
	var model: ManagerModel = _open([], true, false, 11)
	_assert_blocked(model, 11)
	_finish(model)


func test_service_failure_is_banner_and_releases_controls() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "profile.delete", {"id": "fixture"}, 10)
	var model: ManagerModel = _open(plan, true)
	model.delete_profile()
	_pump(model)
	check_contains(model.banner, "Could not delete the profile", "recorded whole-request error in plain words")
	check_contains(model.problem_copy, "profile.delete - EAWR-MODS-SVC-0005", "Copy keeps the method and code")
	check(not model.banner.contains("EAWR-MODS"), "the banner shows no service code (#98)")
	check(not model.busy, "error releases controls")
	_finish(model)


func test_delete_last_profile_restores_first_run_and_dialog_suggestions() -> void:
	for action: String in ["Rename", "New", "Copy"]:
		var plan: Array[Dictionary] = []
		_add(plan, "profile.delete", {"id": "fixture"}, 8)
		_add(plan, "profile.list", {}, 9)
		var model: ManagerModel = _open(plan, true)
		var screen: ManagerScreen = _screen(model)
		var keys: Dictionary = {"Rename": TopMenus.RENAME, "New": TopMenus.NEW_PROFILE, "Copy": TopMenus.NEW_COPY}
		var key: String = keys[action]
		screen.menus.trigger(key)
		var dialog: ConfirmationDialog = screen.get_node("%ProfileDialog") as ConfirmationDialog
		dialog.hide()
		model.delete_profile()
		_pump(model)
		check(model.first_run, "last deletion returns to first run")
		check_equal((screen.get_node("%Suggested") as VBoxContainer).get_child_count(), 0, "suggestions survive the cancelled dialog")
		screen.free()
		_finish(model)


func test_refresh_preserves_unsaved_launch_editor_and_uses_real_pages() -> void:
	var plan: Array[Dictionary] = []
	_discovery(plan)
	_list_load(plan)
	var model: ManagerModel = _open(plan, true)
	var screen: ManagerScreen = _screen(model)
	var fps: SpinBox = screen.get_node("%FPS") as SpinBox
	fps.value = 60
	model.show_error("Editing error")
	model.refresh()
	_pump(model)
	check_equal(model.records.size(), 2, "refresh replaces catalog through both pages")
	check_equal(fps.value, 60.0, "same-profile refresh preserves editor draft")
	screen.free()
	_finish(model)


func test_first_run_focus_and_main_focus_order() -> void:
	for existing: bool in [false, true]:
		var model: ManagerModel = _open([], existing)
		var screen: ManagerScreen = _screen(model)
		var names: Array[String] = ["Refresh", "NewProfile"]
		if not existing:
			var opener: Button = screen.get_node("%NewProfile") as Button
			for waiting: String in ["PicksName", "AddFromSteam", "AddFromZip", "CreateFromPicks"]:
				check(opener.get_node(opener.focus_next) != screen.get_node("%" + waiting), waiting + " waits in step 2: out of the focus ring")
		if existing:
			names = ["ProfilePicker", "ProfileMenu", "WorkshopMenu", "Refresh", "AdvancedMode", "Layers", "RenameLayer", "ResetLayerName", "OpenWorkshop", "AddMenu", "SaveOrder", "RevertOrder"]
		for index: int in names.size() - 1:
			var control: Control = screen.get_node("%" + names[index]) as Control
			var next: Control = screen.get_node("%" + names[index + 1]) as Control
			if control is SpinBox:
				var spin: SpinBox = control
				control = spin.get_line_edit()
			if next is SpinBox:
				var next_spin: SpinBox = next
				next = next_spin.get_line_edit()
			check_equal(control.get_node(control.focus_next), next, "focus after " + names[index])
		screen.free()
		_finish(model)


func test_running_profile_blocks_edits_and_launch() -> void:
	var model: ManagerModel = _open([], true)
	model.game_profile = "fixture"
	var original: Dictionary = model.selected.duplicate(true)
	var screen: ManagerScreen = _screen(model)
	check((screen.get_node("%Play") as Button).disabled, "play disabled")
	check(screen.menus.is_disabled(TopMenus.RENAME), "rename disabled")
	check(screen.menus.is_disabled(TopMenus.DELETE), "delete disabled")
	check((screen.get_node("%SaveLaunch") as Button).disabled, "launch settings disabled")
	check((screen.get_node("%Layers") as LoadOrderTree).locked, "load order locked")
	model.rename_profile("changed")
	model.delete_profile()
	model.save_launch(30)
	model.save_order(original)
	check_equal(model.selected, original, "locked profile unchanged")
	check_equal(model.client.pending_count(), 0, "no edits sent")
	model.game_profile = "another-profile"
	model.save_launch(30, true)
	check_contains(model.banner, "already starting or running", "second launch explains game lock")
	screen.free()
	_finish(model)


## Issue 20: while a game runs another profile, the selected profile keeps every edit control (the lock is per profile).
func test_a_running_other_profile_leaves_this_one_editable() -> void:
	var model: ManagerModel = _open([], true)
	model.game_profile = "another-profile"
	model.service_locks = {"another-profile": [1.0]}
	var screen: ManagerScreen = _screen(model)
	check(not model.selected_locked(), "the selected profile is not locked")
	check(not screen.menus.is_disabled(TopMenus.RENAME), "rename enabled")
	check(not screen.menus.is_disabled(TopMenus.DELETE), "delete enabled")
	check(not (screen.get_node("%SaveLaunch") as Button).disabled, "launch settings enabled")
	check(not (screen.get_node("%Layers") as LoadOrderTree).locked, "load order editable")
	model.game_profile = str(model.selected.get("id", ""))
	screen.render()
	check((screen.get_node("%Layers") as LoadOrderTree).locked, "the same screen locks once this profile runs")
	screen.free()
	_finish(model)


func test_skip_intros_reaches_the_saved_launch() -> void:
	var profile: Dictionary = _profile()
	profile["launch"] = {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72, "skip_intros": true}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": profile}, 5)
	_list_load(plan)
	var model: ManagerModel = _open(plan, true)
	model.save_launch(72, false, false, false, true)
	_pump(model)
	check(not model.banner.contains("EAWR-MODS-SVC"), "profile save includes skip_intros")
	_finish(model)


func test_render_driver_reaches_the_saved_launch() -> void:
	var profile: Dictionary = _profile()
	profile["launch"] = {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72, "render_driver": "d3d12"}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": profile}, 5)
	_list_load(plan)
	var model: ManagerModel = _open(plan, true)
	model.save_launch(72, false, false, false, false, "d3d12")
	_pump(model)
	check(not model.banner.contains("EAWR-MODS-SVC"), "profile save includes render_driver")
	_finish(model)


func test_game_root_state_preserves_other_launcher_fields() -> void:
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1))
	var folder: String = ProjectSettings.globalize_path("user://game-root-state-test")
	DirAccess.make_dir_recursive_absolute(folder)
	model.game_state_path = folder.path_join("launcher.json")
	check(UpdateJsonFile.write(model.game_state_path, {"schema": "eawr-launcher/1", "last_profile": "mine"}), "seed state")
	check(model._save_game_root("/a game/folder"), "save selected root")
	var state: Dictionary = UpdateJsonFile.read(model.game_state_path)
	check_equal(state.get("game_root"), "/a game/folder", "validated root is saved")
	check_equal(state.get("last_profile"), "mine", "other launcher state is preserved")
	DirAccess.remove_absolute(model.game_state_path)
	DirAccess.remove_absolute(folder)


func test_choosing_game_folder_sends_hint_and_rediscovers() -> void:
	var plan: Array[Dictionary] = []
	_add(plan, "game.find", {"hint": "/chosen folder"}, 2)
	_discovery(plan)
	_add(plan, "profile.list", {}, 9)
	var model: ManagerModel = _open(plan, false, true)
	model.choose_game_folder("/chosen folder")
	_pump(model)
	check(not model.game_root().is_empty(), "validated game root reaches the manager")
	_finish(model)

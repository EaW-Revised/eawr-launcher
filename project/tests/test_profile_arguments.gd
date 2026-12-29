extends ManagerTestCase


class InstanceLauncher extends GameLauncher:
	var received: PackedStringArray = []

	func _start_instance(_executable: String, args: PackedStringArray) -> int:
		received = args
		return 123


func test_split_and_reject_non_player_switches() -> void:
	var parsed: ProfileArguments = ProfileArguments.new("  --name='two words'\t\"\" \"folder\\file\"  ")
	check_equal(parsed.values, PackedStringArray(["--name=two words", "", "folder\\file"]), "quotes and whitespace")
	check(not ProfileArguments.new('"unfinished').error.is_empty(), "unclosed quotes stop Play")
	for text: String in ["--eawr-capture", '--eawr-audio "--eawr-report"', "--eawr-new-probe", "--eawr-aa=4"]:
		var rejected: ProfileArguments = ProfileArguments.new(text)
		check(rejected.values.is_empty() and not rejected.error.is_empty(), "reject the whole line for " + text)


func test_play_saves_locally_and_hands_over_only_player_arguments() -> void:
	var profile: Dictionary = _profile()
	profile["launch"] = {"mode": "front-end", "render_thread": "separate", "frame_rate_limit": 72}
	var plan: Array[Dictionary] = []
	_add(plan, "chain.resolve", _resolve_params(), 4)
	_add(plan, "profile.save", {"profile": profile}, 5)
	var model: ManagerModel = _open(plan, true, false, 4, [], '{"other":"kept"}')
	var path: String = "user://profile-arguments-action.json"
	var launcher: InstanceLauncher = InstanceLauncher.new({"--eawr-launch-loop": path})
	launcher.model = model
	var text: String = '--eawr-frame-diag-csv "my folder/frames.csv"'
	var expected: Array = ["--eawr-frame-diag-csv", "my folder/frames.csv"]
	DirAccess.remove_absolute(path)
	model.play_requested.connect(func(saved: Dictionary, root: String) -> void:
		check(launcher.play(saved, root), "publish launch request"))
	check_equal(model.names.launch_arguments("fixture"), "", "old settings default empty")
	var screen: ManagerScreen = _screen(model)
	var field: LineEdit = screen.get_node("%LaunchArguments") as LineEdit
	check(field.editable and field.text.is_empty(), "old profile accepts arguments")
	field.text = text
	(screen.get_node("%UseMyFPS") as CheckBox).button_pressed = false
	(screen.get_node("%FPS") as SpinBox).value = 72
	(screen.get_node("%Play") as Button).pressed.emit()
	check_equal(model.names.launch_arguments("fixture"), "", "wait for service acceptance")
	_pump(model)
	screen.free()
	screen = _screen(model)
	check_equal((screen.get_node("%LaunchArguments") as LineEdit).text, text, "reopen the selected profile")
	screen.free()
	var names: LayerNames = LayerNames.new(NAMES_PATH)
	check_equal(names.setting("other"), "kept", "other settings retained")
	check_equal(names.launch_arguments("fixture"), text, "original text survives reload")
	check_equal(names.launch_arguments("other"), "", "no leak to a second profile")
	var action: Dictionary = ManagerState.object(JSON.parse_string(FileAccess.get_file_as_string(path)))
	check_equal(action.get("arguments"), expected, "native request receives an array")
	DirAccess.remove_absolute(str(action.get("mod_names_file", "")))
	DirAccess.remove_absolute(path)
	var direct: PackedStringArray = launcher.arguments_for(profile, "game")
	check(direct.has("--eawr-launcher-start"), "direct game keeps player settings")
	check_equal(direct.slice(direct.size() - 2), PackedStringArray(expected), "direct arguments")
	launcher.options = {"--eawr-mods-service": "service"}
	check_equal(launcher.play_instance(profile, "data", "game"), 123, "additional instance")
	check_equal(launcher.received.slice(launcher.received.find("--") + 1), PackedStringArray(expected), "instance arguments")
	check(names.set_launch_arguments("fixture", "--eawr-report"), "simulate edited settings")
	launcher.options = {"--eawr-launch-loop": path}
	check(not launcher.play(profile, "game") and not FileAccess.file_exists(path), "recheck at handoff")
	check(names.set_launch_arguments("fixture", ""), "clear the field")
	check(launcher.play(profile, "game"), "ordinary launch")
	action = ManagerState.object(JSON.parse_string(FileAccess.get_file_as_string(path)))
	check(not action.has("arguments"), "empty field leaves request unchanged")
	DirAccess.remove_absolute(str(action.get("mod_names_file", "")))
	DirAccess.remove_absolute(path)
	_finish(model)

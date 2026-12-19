extends OrderTestCase
## The list shows the base game on top and the strongest mod at the bottom (game#10294). Only the display turned:
## the stored layer order, the saved profile, the modlist.txt text and the game's arguments are what they were.

## Stored strongest first, as before the flip.
const STORED: Array[String] = ["Alpha", "Bravo", "Charlie"]


func test_shown_and_stored_are_inverses() -> void:
	for befores: Array in [[], [0], [1], [3], [0, 2], [1, 1], [2, 3]]:
		var separators: Array[Dictionary] = []
		for index: int in befores.size():
			separators.append({"id": "s%d" % index, "before": befores[index], "label": "S%d" % index})
		var entries: Array[Dictionary] = OrderGroups.items(3, separators)
		check_equal(OrderGroups.stored(OrderGroups.shown(entries)), entries, "round trip %s" % str(befores))


func test_the_base_is_on_top_and_the_stored_order_export_and_launch_line_do_not_change() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = _fill(screen, [{"id": "g", "before": 1, "label": "Group"}])
	check_equal(_shown(editor), "Mods: your load order. The further down a mod is, the stronger it is. | v Group | 1 Charlie | 2 Bravo | v Not in a group | 3 Alpha", "strongest at the bottom")
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers"))
	check_equal(ManagerListState.active_layers(editor.draft).map(_key_of), STORED.map(func(mod: String) -> String: return "mods:" + mod),
		"the saved profile keeps highest priority first")
	check_equal(ModlistFormat.encode(layers, ManagerState.rows(editor.draft.get("separators"))),
		"# Revised Launcher / MO2 modlist — highest priority first\n+Alpha\n-Group_separator\n+Bravo\n+Charlie\n",
		"the exported text is unchanged")
	var arguments: PackedStringArray = GameLauncher.new({"--eawr-game-project": "p"}).arguments_for(
		{"layers": ManagerListState.active_layers(editor.draft), "launch": {"frame_rate_limit": 0}}, "game")
	check_equal(arguments[-1], "<fixture>/Alpha;<fixture>/Bravo;<fixture>/Charlie", "the game gets the same mod chain")
	screen.free()
	_finish(model)


func test_advanced_mode_is_off_by_default_and_adds_the_base_game_and_tabs() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = _fill(screen, [])
	check(not (screen.get_node("%AdvancedMode") as CheckBox).button_pressed, "off by default")
	check_equal(_shown(editor), "Mods: your load order. The further down a mod is, the stronger it is. | 1 Charlie | 2 Bravo | 3 Alpha", "only the mods")
	check_equal(_tabs(screen), "Details, Launch", "the right side offers two tabs")
	check_equal((screen.get_node("%Details") as TabContainer).current_tab, 0, "and opens on Details")
	_show_advanced(editor)
	check_equal(_shown(editor), "Base game (fixed) | Empire at War | Forces of Corruption | Mods: your load order. The further down a mod is, the stronger it is. | 1 Charlie | 2 Bravo | 3 Alpha",
		"the base game above the mods")
	# This service has no records support, so the Records view keeps its own tab hidden.
	check_equal(_tabs(screen), "Details, Load check, Launch, Conflicts, Files", "every tab the service supports")
	check_equal(model.names.setting(AdvancedMode.SETTING), true, "the choice is remembered per user")
	for name: String in ["MoveUp", "MoveDown", "RemoveLayer"]:
		check(screen.get_node_or_null("%" + name) == null, name + " is gone")
	screen.free()
	_finish(model)


func test_delete_removes_the_selected_mod_from_the_order() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = _fill(screen, [])
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	_layer_row(tree, 1).select(LoadOrderTree.COL_NAME)
	editor._selection_changed()
	var press: InputEventKey = InputEventKey.new()
	press.keycode = KEY_DELETE
	press.pressed = true
	tree._gui_input(press)
	check_equal(ManagerState.rows(editor.draft.get("layers")).map(_key_of), ["mods:Alpha", "mods:Charlie"], "Bravo left the order")
	screen.free()
	_finish(model)


func test_delete_removes_every_selected_mod_and_the_pad_opens_the_row_menu() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = _fill(screen, [{"id": "g", "before": 2, "label": "Group"}])
	var tree: LoadOrderTree = screen.get_node("%Layers") as LoadOrderTree
	tree.select_name(_layer_row(tree, 0), false)
	tree.select_name(_layer_row(tree, 1), true)
	editor._selection_changed()
	var pad: InputEventJoypadButton = InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_X
	pad.pressed = true
	tree.gui_input.emit(pad)
	check(editor.extras.menu.visible, "the pad opens the row menu, which holds Remove from profile")
	editor.extras.menu.hide()
	editor.remove_selected()
	check_equal(ManagerState.rows(editor.draft.get("layers")).map(_key_of), ["mods:Charlie"], "both selected mods left the order")
	check_equal(int(str(ManagerState.rows(editor.draft.get("separators"))[0].get("before"))), 0, "the group moved with its mod")
	screen.free()
	_finish(model)


func test_the_load_check_tab_stays_hidden_in_simple_mode_while_checking_before_play() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	_fill(screen, [])
	(screen.get_node("%CheckBeforePlay") as CheckBox).button_pressed = true
	screen.render()
	check_equal(_tabs(screen), "Details, Launch", "no third tab")
	(screen.get_node("%CheckBeforePlay") as CheckBox).button_pressed = false
	screen.free()
	_finish(model)


static func _tabs(screen: ManagerScreen) -> String:
	var tabs: TabContainer = screen.get_node("%Details") as TabContainer
	var shown: PackedStringArray = PackedStringArray()
	for index: int in tabs.get_tab_count():
		if not tabs.is_tab_hidden(index):
			shown.append(tabs.get_tab_control(index).name)
	return ", ".join(shown)


func _fill(screen: ManagerScreen, separators: Array[Dictionary]) -> LoadOrderEditor:
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var layers: Array[Dictionary] = []
	for mod: String in STORED:
		layers.append({"key": "mods:" + mod, "root": "<fixture>/" + mod})
	editor.draft["layers"] = layers
	editor.draft["separators"] = separators
	editor.draft["collapsed"] = {}
	editor.extras.collapsed = {}
	editor.render()
	return editor


static func _key_of(layer: Dictionary) -> String:
	return str(layer.get("key", ""))


## Every row top to bottom: "# name" for a mod, the text of a base row or heading.
static func _shown(editor: LoadOrderEditor) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers"))
	var row: TreeItem = editor._tree.get_root().get_first_child()
	while row != null:
		if row.get_metadata(0) is int:
			parts.append(row.get_text(0) + " " + str(layers[int(str(row.get_metadata(0)))]["key"]).trim_prefix("mods:"))
		else:
			parts.append(row.get_text(0) if not row.get_text(0).is_empty() else row.get_text(LoadOrderTree.COL_NAME).trim_suffix(" ⚠"))
		row = row.get_next()
	return " | ".join(parts)

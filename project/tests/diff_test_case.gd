class_name DiffTestCase
extends TestCase
## A manager model on FakeCopyService with one saved profile, and the file actions the conflict view calls.

var service: FakeCopyService
var model: ManagerModel
var actions: FileActions
var opened: PackedStringArray = PackedStringArray()
var started: Array[PackedStringArray] = []
var messages: PackedStringArray = PackedStringArray()
var dirty: bool = false

var _root: String = ""


func open_actions() -> void:
	_root = "user://test-diff-" + Crypto.new().generate_random_bytes(8).hex_encode()
	DirAccess.make_dir_recursive_absolute(_root)
	service = FakeCopyService.new()
	service.add_profile("p1", "Test", ["mods:A1", "mods:B1"])
	var client: ModsServiceClient = ModsServiceClient.new(1)
	client.start(service)
	client.poll()
	model = ManagerModel.new(client, LayerNames.new(_root + "/settings.json"))
	model.profile_lists.state.directory = _root + "/lists"
	model.begin()
	pump()
	actions = FileActions.new()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.get_child(0).add_child(actions)
	actions.opener.copies_dir = _root + "/copies"
	actions.opener.shell_open = func(path: String) -> int:
		opened.append(path)
		return OK
	actions.opener.start = func(program: String, arguments: PackedStringArray) -> int:
		var command: PackedStringArray = PackedStringArray([program])
		command.append_array(arguments)
		started.append(command)
		return 1
	actions.opener.folder_exists = func(_path: String) -> bool: return true
	actions.opener.text_editor = func() -> PackedStringArray: return PackedStringArray(["<system>/texteditor"])
	actions.setup(model, func() -> bool: return dirty)
	actions.window.threaded = false
	actions.patch_done.connect(func(message: String, _layer: Dictionary) -> void: messages.append(message))
	actions.reported.connect(func(message: String) -> void: messages.append(message))


func pump() -> void:
	for index: int in 40:
		model.client.poll()


func node(unique: String) -> Node:
	return actions.window.find_child(unique, true, false)


func text_of(unique: String) -> String:
	return str(node(unique).get("text"))


func layer_keys() -> PackedStringArray:
	var keys: PackedStringArray = PackedStringArray()
	for layer: Dictionary in ManagerModel.rows(model.selected.get("layers")):
		keys.append(str(layer.get("key")))
	return keys


func close_actions() -> void:
	actions.free()
	model.client.shutdown()
	_remove(_root)


static func _remove(path: String) -> void:
	for folder: String in DirAccess.get_directories_at(path):
		_remove(path.path_join(folder))
	for file: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)

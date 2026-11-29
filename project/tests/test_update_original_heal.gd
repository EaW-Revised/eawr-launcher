extends TestCase
## Issue #96: an install that is already split (an old launcher in the original folder) is healed by the updated
## version, and the hand-over stub the folder then starts from does what the launcher's own restart does.

const PROJECT_TEXT: String = "config_version=5\r\n\r\n[application]\r\n\r\nconfig/name=\"EAWR Mods\"\r\nrun/main_scene=\"res://main.tscn\"\r\n"


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


## A player folder as the package lays it out (only the files the identity check and the stub care about).
func _original(base: String, name: String = "kit") -> String:
	var folder: String = base.path_join(name)
	for file_name: String in ["EAWR.exe", "EAWR Mods.exe", "launcher/main.tscn"]:
		_write(folder.path_join(file_name), "x")
	_write(folder.path_join("launcher/project.godot"), PROJECT_TEXT)
	return folder


## {"store", "original", "base"}: version 0.3.11 selected and confirmed, the native log naming the original's engine.
func _world(name: String) -> Dictionary:
	var base: String = UpdateFixture.temp_dir(name)
	var store: UpdateStore = UpdateStore.new(base.path_join("userdata/updates"))
	for version: String in ["0.3.9", "0.3.11"]:
		_write(store.version_dir(version).path_join("EAWR.exe"), "x")
		store.mark_verified(version, "m")
	check(store.activate("0.3.11", "b"), "0.3.11 selected")
	store.confirm("0.3.11")
	var original: String = _original(base)
	_write(base.path_join("userdata/launcher/launcher.log"),
		"2026-11-29 20:00:00 launcher started\r\n2026-11-29 20:00:01 starting %s/godot/Godot_v4.7.2-stable_win64.exe\r\n" % original)
	return {"store": store, "original": original, "base": base}


func test_the_log_names_the_original_folder() -> void:
	var world: Dictionary = _world("heal-a")
	var store: UpdateStore = world["store"]
	var log_path: String = str(world["base"]).path_join("userdata/launcher/launcher.log")
	check_equal(UpdateOriginalHeal.candidates(log_path, store.versions_dir()), PackedStringArray([str(world["original"])]), "the original is found")
	# Managed folders, repeated lines and folders that are not a player folder are never candidates.
	_write(log_path, FileAccess.get_file_as_string(log_path)
		+ "2026-11-29 20:05:00 starting %s/godot/Godot_v4.7.2-stable_win64.exe\n" % store.version_dir("0.3.11")
		+ "2026-11-29 20:06:00 starting %s/godot/Godot_v4.7.2-stable_win64.exe\n" % str(world["original"])
		+ "2026-11-29 20:07:00 starting %s/other/godot/Godot_v4.7.2-stable_win64.exe\n" % str(world["base"]))
	check_equal(UpdateOriginalHeal.candidates(log_path, store.versions_dir()).size(), 1, "only the one real original")
	check_equal(UpdateOriginalHeal.candidates(str(world["base"]).path_join("missing.log"), store.versions_dir()).size(), 0, "no log, no candidate")


func test_heal_points_the_start_scene_at_the_stub() -> void:
	var world: Dictionary = _world("heal-b")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	var healed: PackedStringArray = UpdateOriginalHeal.run(store, store.version_dir("0.3.11"))
	check_equal(healed, PackedStringArray([original]), "the original was healed")
	var project: String = FileAccess.get_file_as_string(original.path_join("launcher/project.godot"))
	check_contains(project, "run/main_scene=\"res://handover/handover_stub.tscn\"", "start scene is the stub")
	check_contains(project, "config/name=\"EAWR Mods\"\r\n", "everything else, line endings included, is as it was")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot.before-handover")), PROJECT_TEXT, "a backup of the original keeps the way back")
	for name: String in ["handover_stub.gd", "handover_stub.tscn"]:
		check_equal(FileAccess.get_file_as_bytes(original.path_join("launcher/handover/" + name)), FileAccess.get_file_as_bytes("res://handover/" + name), name + " copied")
	check_equal(FileAccess.get_file_as_bytes(original.path_join("launcher/handover/apply_update_helper.gd")),
		FileAccess.get_file_as_bytes("res://src/updater/apply_update_helper.gd"), "the helper travels with the stub")
	# A second start changes nothing and keeps the first backup.
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11")), PackedStringArray([original]), "healing again is a no-op that still reports the folder")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot.before-handover")), PROJECT_TEXT, "backup untouched")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot")), project, "project.godot untouched")


func test_nothing_is_healed_unless_the_confirmed_selected_version_runs() -> void:
	var world: Dictionary = _world("heal-c")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.9")).size(), 0, "not the selected version")
	check_equal(UpdateOriginalHeal.run(store, original).size(), 0, "a portable folder heals nothing")
	store.activate("0.3.9", "b")
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.9")).size(), 0, "an unconfirmed version heals nothing")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot")), PROJECT_TEXT, "the original folder is untouched")


func test_a_folder_that_is_not_ours_is_left_alone() -> void:
	var world: Dictionary = _world("heal-d")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	var odd: String = "[application]\nconfig/name=\"EAWR Mods\"\nrun/main_scene=\"res://somewhere_else.tscn\"\n"
	_write(original.path_join("launcher/project.godot"), odd)
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11")).size(), 0, "an unknown start scene is not patched")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot")), odd, "unchanged")
	check(not FileAccess.file_exists(original.path_join("launcher/project.godot.before-handover")), "no backup written")
	DirAccess.remove_absolute(original.path_join("EAWR Mods.exe"))
	_write(original.path_join("launcher/project.godot"), PROJECT_TEXT)
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11")).size(), 0, "a folder without EAWR Mods.exe is not a player folder")


func _stub(world: Dictionary) -> Node:
	var store: UpdateStore = world["store"]
	var script: GDScript = load("res://handover/handover_stub.gd")
	var stub: Node = script.new()
	stub.set("updates_root", store.root)
	stub.set("player_root", str(world["original"]))
	stub.set("helper_source", "res://src/updater/apply_update_helper.gd")
	return stub


func test_the_stub_asks_the_native_parent_for_the_same_restart_as_the_launcher() -> void:
	var world: Dictionary = _world("heal-e")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	var action: String = str(world["base"]).path_join("userdata/launcher/next-action.json")
	var stub: Node = _stub(world)
	check_equal(stub.call("_target_version"), "0.3.11", "the selected version")
	var arguments: Dictionary = {"--eawr-launch-loop": action, "--eawr-game-root": "game"}
	check(UpdateData.flag(stub.call("_may_try", "0.3.11")), "a confirmed version has no try limit")
	check(UpdateData.flag(stub.call("_hand_over", "0.3.11", arguments)), "the restart was published")
	var request: Dictionary = UpdateJsonFile.read(action)
	check_equal(request["action"], "apply-update", "same action as the launcher's")
	var native: PackedStringArray = ["--mods", "--user-data", str(world["base"]).path_join("userdata"), "--game-root", "game"]
	var helper: String = store.root.path_join("helper/apply_update_helper.gd")
	var expected: PackedStringArray = PackedStringArray(["--headless", "--script", helper])
	expected.append_array(UpdateApply.helper_arguments(store.root, OS.get_process_id(), store.version_dir("0.3.11").path_join("EAWR.exe"),
		native, native, original.path_join("EAWR.exe")))
	check_equal(PackedStringArray(UpdateData.list(request["arguments"])), expected, "the helper command is the one UpdateApply builds")
	check(FileAccess.file_exists(helper), "the helper copy is in place")
	stub.free()


func test_the_stub_falls_back_to_the_folders_own_launcher() -> void:
	var world: Dictionary = _world("heal-f")
	var store: UpdateStore = world["store"]
	var action: String = str(world["base"]).path_join("userdata/launcher/next-action.json")
	store.activate("0.3.9", "b")
	store.activate("0.3.11", "b")
	var stub: Node = _stub(world)
	check(not UpdateData.flag(stub.call("_hand_over", "0.3.11", {})), "without a launch-loop file (not started by EAWR.exe) it stays")
	DirAccess.remove_absolute(store.version_dir("0.3.11").path_join("EAWR.exe"))
	check(not UpdateData.flag(stub.call("_hand_over", "0.3.11", {"--eawr-launch-loop": action})), "a target without EAWR.exe is not used")
	check(not FileAccess.file_exists(action), "nothing was published")
	_write(store.root.path_join("current.json"), "{ garbage")
	check_equal(stub.call("_target_version"), "0.3.9", "a corrupt current.json falls back to previous.json")
	DirAccess.remove_absolute(store.version_dir("0.3.9").path_join(".verified"))
	check_equal(stub.call("_target_version"), "", "nothing verified: the folder's own launcher opens")
	_write(store.root.path_join("current.json"), "{\"version\": \"../escape\"}")
	check_equal(stub.call("_target_version"), "", "a pointer that leaves versions/ selects nothing")
	stub.free()


func test_the_stub_gives_up_on_a_version_that_never_confirms() -> void:
	var world: Dictionary = _world("heal-g")
	var store: UpdateStore = world["store"]
	store.activate("0.3.9", "b")
	store.activate("0.3.11", "b")
	var stub: Node = _stub(world)
	var tries: Array[bool] = []
	for start: int in 4:
		tries.append(UpdateData.flag(stub.call("_may_try", "0.3.11")))
	check_equal(tries, [true, true, false, false] as Array[bool], "two tries, then the folder's own launcher")
	store.confirm("0.3.11")
	check(UpdateData.flag(stub.call("_may_try", "0.3.11")), "confirmed again: handed over again")
	stub.free()

extends TestCase
## Issue #96: an install that is already split (an old launcher in the original folder) is healed by the updated
## version, and the hand-over stub the folder then starts from does what the launcher's own restart does.

const PROJECT_TEXT: String = "config_version=5\r\n\r\n[application]\r\n\r\nconfig/name=\"EAWR Mods\"\r\nrun/main_scene=\"res://main.tscn\"\r\n"


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _engine(folder: String) -> String:
	return folder + "/godot/Godot_v4.7.2-stable_win64.exe"


## A player folder as the package lays it out (only the files the identity check and the stub care about).
func _original(base: String, name: String = "kit") -> String:
	var folder: String = base.path_join(name)
	for file_name: String in ["EAWR.exe", "EAWR Mods.exe", "launcher/main.tscn"]:
		_write(folder.path_join(file_name), "x")
	_write(folder.path_join("launcher/project.godot"), PROJECT_TEXT)
	return folder


## The real layout: the launcher's user:// (updates/) and the native launcher's user-data folder are DIFFERENT folders,
## and the log names the engine of the original player folder. Version 0.3.11 is selected but not yet confirmed (a fresh start).
## {"store", "original", "base", "log"}
func _world(name: String) -> Dictionary:
	var base: String = UpdateFixture.temp_dir(name)
	var store: UpdateStore = UpdateStore.new(base.path_join("EAWR Mods/updates"))
	for version: String in ["0.3.9", "0.3.11"]:
		_write(store.version_dir(version).path_join("EAWR.exe"), "x")
		_write(store.version_dir(version).path_join("Revised Launcher.exe"), "new stub")
		store.mark_verified(version, "m")
	check(store.activate("0.3.11", "b"), "0.3.11 selected")
	var original: String = _original(base)
	var log_path: String = base.path_join("EAWR Viewer/launcher/launcher.log")
	_write(log_path, "2026-11-29 20:00:00 launcher started\r\n2026-11-29 20:00:01 starting %s/godot/Godot_v4.7.2-stable_win64.exe\r\n" % original
		+ "2026-11-29 20:01:00 starting %s\r\n" % _engine(store.version_dir("0.3.11")))
	return {"store": store, "original": original, "base": base, "log": log_path}


## One managed start of 0.3.11: confirms it (the first start) and runs the heal.
func _first_start(world: Dictionary) -> PackedStringArray:
	var store: UpdateStore = world["store"]
	var fresh: bool = store.pending_confirm() == "0.3.11"
	store.confirm("0.3.11")
	UpdateOriginalHeal.shortcut_override = func(_target: String) -> bool: return true
	var result: PackedStringArray = UpdateOriginalHeal.run(store, store.version_dir("0.3.11"), str(world["log"]), fresh)
	UpdateOriginalHeal.shortcut_override = Callable()
	return result


func test_old_and_new_entry_points_are_accepted_and_migrated() -> void:
	var world: Dictionary = _world("heal-entry")
	var original: String = world["original"]
	check(UpdateOriginalHeal.is_player_folder(original), "legacy install recognized")
	check_equal(_first_start(world), PackedStringArray([original]), "legacy install healed")
	check(FileAccess.file_exists(original.path_join("Revised Launcher.exe")), "new entry copied")
	check(not FileAccess.file_exists(original.path_join("EAWR Mods.exe")), "old entry removed after success")
	_write(original.path_join("launcher/project.godot"), PROJECT_TEXT.replace("EAWR Mods", "Revised Launcher"))
	check(UpdateOriginalHeal.is_player_folder(original), "new install recognized")
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.HEALED, "new install heals normally")


func test_a_new_install_updates_normally() -> void:
	var world: Dictionary = _world("heal-new-entry")
	var original: String = world["original"]
	DirAccess.remove_absolute(original.path_join("EAWR Mods.exe"))
	_write(original.path_join("Revised Launcher.exe"), "new stub")
	_write(original.path_join("launcher/project.godot"), PROJECT_TEXT.replace("EAWR Mods", "Revised Launcher"))
	check_equal(_first_start(world), PackedStringArray([original]), "new install updates")
	check(FileAccess.file_exists(original.path_join("Revised Launcher.exe")), "new entry remains available")
	check_contains(FileAccess.get_file_as_string(original.path_join("launcher/project.godot")), "handover_stub.tscn", "new install hands over")


func test_missing_new_starter_leaves_the_old_one_for_retry() -> void:
	var world: Dictionary = _world("heal-entry-failure")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	DirAccess.remove_absolute(store.version_dir("0.3.11").path_join("Revised Launcher.exe"))
	check_equal(_first_start(world).size(), 0, "missing new starter cannot complete migration")
	check(FileAccess.file_exists(original.path_join("EAWR Mods.exe")), "old entry remains available")
	check_equal(store.heal_target(), original, "migration remains queued for retry")


func test_the_last_start_line_names_the_original_folder() -> void:
	var world: Dictionary = _world("heal-a")
	var store: UpdateStore = world["store"]
	var log_path: String = world["log"]
	var versions: String = store.versions_dir()
	check_equal(UpdateOriginalHeal.last_original(log_path, versions), str(world["original"]), "the original is found")
	# Only the line directly before this session's own (managed) line counts, and only when it is a player folder.
	var original_line: String = "2026-11-29 20:00:01 starting %s\n" % _engine(str(world["original"]))
	var other_line: String = "2026-11-29 20:02:00 starting %s\n" % _engine(str(world["base"]).path_join("other"))
	var own_line: String = "2026-11-29 20:03:00 starting %s\n" % _engine(store.version_dir("0.3.11"))
	_write(log_path, original_line + other_line + own_line)
	check_equal(UpdateOriginalHeal.last_original(log_path, versions), "", "the line before ours is not a player folder: nothing, never an older line")
	_write(log_path, original_line + own_line)
	check_equal(UpdateOriginalHeal.last_original(log_path, versions), str(world["original"]), "original, then ours")
	_write(log_path, original_line)
	check_equal(UpdateOriginalHeal.last_original(log_path, versions), "", "no session line of ours: nothing")
	check_equal(UpdateOriginalHeal.last_original(str(world["base"]).path_join("missing.log"), versions), "", "no log, no folder")


func test_a_log_naming_several_originals_heals_only_the_last() -> void:
	var world: Dictionary = _world("heal-several")
	var older: String = _original(str(world["base"]), "older-copy")
	var log_path: String = world["log"]
	_write(log_path, "2026-11-01 10:00:00 starting %s/godot/Godot_v4.7.2-stable_win64.exe\n" % older + FileAccess.get_file_as_string(log_path))
	check_equal(_first_start(world), PackedStringArray([str(world["original"])]), "only the folder that started this update")
	check_equal(FileAccess.get_file_as_string(older.path_join("launcher/project.godot")), PROJECT_TEXT, "the older copy is untouched")
	check(not DirAccess.dir_exists_absolute(older.path_join("launcher/handover")), "no stub in the older copy")


func test_a_managed_to_managed_update_heals_nothing() -> void:
	var world: Dictionary = _world("heal-m2m")
	var store: UpdateStore = world["store"]
	var log_path: String = world["log"]
	# Version 0.3.9 (managed) started 0.3.11: the log is [original, managed 0.3.9, managed 0.3.11].
	_write(log_path, "2026-11-01 10:00:00 starting %s\n" % _engine(str(world["original"]))
		+ "2026-11-29 20:00:00 starting %s\n" % _engine(store.version_dir("0.3.9"))
		+ "2026-11-29 20:01:00 starting %s\n" % _engine(store.version_dir("0.3.11")))
	check_equal(UpdateOriginalHeal.last_original(log_path, store.versions_dir()), "", "a managed line before ours: nothing")
	check_equal(_first_start(world).size(), 0, "the stale original is not healed")
	check_equal(FileAccess.get_file_as_string(str(world["original"]).path_join("launcher/project.godot")), PROJECT_TEXT, "the original is untouched")
	check(not FileAccess.file_exists(str(world["original"]).path_join("launcher/project.godot.before-handover")), "no backup made")
	check_equal(store.heal_target(), "", "nothing remembered")


func test_an_original_to_managed_update_heals_that_one_folder() -> void:
	var world: Dictionary = _world("heal-o2m")
	check_equal(_first_start(world), PackedStringArray([str(world["original"])]), "the one original that started the update")


func test_interleaved_sessions_of_two_installs_heal_the_right_folder_each() -> void:
	var world: Dictionary = _world("heal-two")
	var store: UpdateStore = world["store"]
	var log_path: String = world["log"]
	var second: String = _original(str(world["base"]), "second-install")
	var first_line: String = "2026-11-29 20:00:01 starting %s\n" % _engine(str(world["original"]))
	var second_line: String = "2026-11-29 20:00:02 starting %s\n" % _engine(second)
	var own_line: String = "2026-11-29 20:03:00 starting %s\n" % _engine(store.version_dir("0.3.11"))
	# Either order: the install that started this update is the line right before ours.
	_write(log_path, first_line + second_line + own_line)
	check_equal(UpdateOriginalHeal.last_original(log_path, store.versions_dir()), second, "first install, then second, then ours")
	_write(log_path, second_line + first_line + own_line)
	check_equal(UpdateOriginalHeal.last_original(log_path, store.versions_dir()), str(world["original"]), "second install, then first, then ours")
	check_equal(_first_start(world), PackedStringArray([str(world["original"])]), "healed the one before ours only")
	check_equal(FileAccess.get_file_as_string(second.path_join("launcher/project.godot")), PROJECT_TEXT, "the other install is untouched")


func test_backslash_and_unicode_windows_paths_are_found() -> void:
	var world: Dictionary = _world("heal-win")
	var store: UpdateStore = world["store"]
	var folder: String = _original(str(world["base"]), "Spiel Ordner äö")
	var log_path: String = world["log"]
	var slash: String = char(92)
	_write(log_path, "2026-11-29 20:00:01 starting %s%sgodot%sGodot_v4.7.2-stable_win64.exe\r\n" % [folder.replace("/", slash), slash, slash]
		+ "2026-11-29 20:01:00 starting %s\r\n" % _engine(store.version_dir("0.3.11")).replace("/", slash))
	check_equal(UpdateOriginalHeal.last_original(log_path, store.versions_dir()), folder, "backslashes and unicode survive")


func test_heal_points_the_start_scene_at_the_stub() -> void:
	var world: Dictionary = _world("heal-b")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	check_equal(_first_start(world), PackedStringArray([original]), "the original was healed on the first start")
	var project: String = FileAccess.get_file_as_string(original.path_join("launcher/project.godot"))
	check_contains(project, "run/main_scene=\"res://handover/handover_stub.tscn\"", "start scene is the stub")
	check_contains(project, "config/name=\"EAWR Mods\"\r\n", "everything else, line endings included, is as it was")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot.before-handover")), PROJECT_TEXT, "a backup of the original keeps the way back")
	check(not FileAccess.file_exists(original.path_join("launcher/project.godot.tmp")), "no temp file is left")
	for name: String in ["handover_stub.gd", "handover_stub.tscn"]:
		check_equal(FileAccess.get_file_as_bytes(original.path_join("launcher/handover/" + name)), FileAccess.get_file_as_bytes("res://handover/" + name), name + " copied")
	check_equal(FileAccess.get_file_as_bytes(original.path_join("launcher/handover/apply_update_helper.gd")),
		FileAccess.get_file_as_bytes("res://src/updater/apply_update_helper.gd"), "the helper travels with the stub")
	check_equal(store.heal_target(), "", "the job is done")
	# The second start does nothing (it is not a fresh start any more); backup and file stay.
	check_equal(_first_start(world).size(), 0, "a second start heals nothing")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot.before-handover")), PROJECT_TEXT, "backup untouched")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot")), project, "project.godot untouched")


func test_unzipping_over_a_healed_folder_refreshes_the_backup() -> void:
	var world: Dictionary = _world("heal-rezip")
	var original: String = world["original"]
	_first_start(world)
	_write(original.path_join("launcher/project.godot"), PROJECT_TEXT + "; newer\n")
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.HEALED, "healed again")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot.before-handover")), PROJECT_TEXT + "; newer\n", "the backup follows the file it replaced")


func test_an_opt_out_marker_keeps_the_folder_alone() -> void:
	var world: Dictionary = _world("heal-off")
	var original: String = world["original"]
	_write(original.path_join("launcher/handover.off"), "")
	check_equal(_first_start(world).size(), 0, "opted out")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot")), PROJECT_TEXT, "untouched")
	var store: UpdateStore = world["store"]
	check_equal(store.heal_target(), "", "and not retried")


func test_a_failed_temp_write_leaves_the_original_file_and_is_retried() -> void:
	var world: Dictionary = _world("heal-fail")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	var project: String = original.path_join("launcher/project.godot")
	# A folder where the temp file must go: the temp file cannot be opened.
	DirAccess.make_dir_recursive_absolute(project + ".tmp")
	check_equal(_first_start(world).size(), 0, "nothing healed")
	check_equal(FileAccess.get_file_as_string(project), PROJECT_TEXT, "project.godot untouched")
	check_equal(store.heal_target(), original, "kept for the next managed start")
	DirAccess.remove_absolute(project + ".tmp")
	UpdateOriginalHeal.shortcut_override = func(_target: String) -> bool: return true
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11")), PackedStringArray([original]), "the next start heals it")
	UpdateOriginalHeal.shortcut_override = Callable()
	check_contains(FileAccess.get_file_as_string(project), "handover_stub.tscn", "healed")


func test_a_short_write_never_replaces_the_good_file() -> void:
	var world: Dictionary = _world("heal-short")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	var project: String = original.path_join("launcher/project.godot")
	UpdateOriginalHeal.store_override = func(file: FileAccess, text: String) -> bool:
		file.store_string(text.substr(0, int(text.length() * 0.5)))
		return true
	var healed: PackedStringArray = _first_start(world)
	UpdateOriginalHeal.store_override = Callable()
	check_equal(healed.size(), 0, "a truncated temp file is not accepted")
	check_equal(FileAccess.get_file_as_string(project), PROJECT_TEXT, "project.godot is the good original")
	check(not FileAccess.file_exists(project + ".tmp"), "the short temp file is removed")
	check_equal(store.heal_target(), original, "retried later")
	UpdateOriginalHeal.store_override = func(_file: FileAccess, _text: String) -> bool:
		return false
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11")).size(), 0, "a failed store is not accepted either")
	UpdateOriginalHeal.store_override = Callable()
	check_equal(FileAccess.get_file_as_string(project), PROJECT_TEXT, "still the original")


func test_a_folder_that_is_not_a_player_folder_is_refused() -> void:
	var world: Dictionary = _world("heal-id")
	var original: String = world["original"]
	_write(original.path_join("launcher/project.godot"), PROJECT_TEXT.replace("EAWR Mods", "Something Else"))
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.REFUSED, "another project name is not ours")
	_write(original.path_join("launcher/project.godot"), PROJECT_TEXT)
	DirAccess.remove_absolute(original.path_join("launcher/main.tscn"))
	check_equal(_first_start(world).size(), 0, "a folder without launcher/main.tscn is not a player folder")


func test_the_first_start_through_the_handover_runs_the_heal() -> void:
	var world: Dictionary = _world("heal-start")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	var work: String = str(world["base"])
	var settings: UpdateSettings = UpdateSettings.new(work.path_join("settings.json"))
	var download: UpdateDownload = UpdateDownload.new()
	var client: UpdateClient = UpdateClient.new(settings, store, download)
	client.add_child(download)
	# This install still lives in the pre-0.2.7 shared store: only there is a folder healed.
	client.legacy_root = store.root
	UpdateOriginalHeal.shortcut_override = func(_target: String) -> bool: return true
	check_equal(UpdateHandover.on_start(client, store.version_dir("0.3.11"), str(world["log"])).size(), 0, "a managed folder stays")
	UpdateOriginalHeal.shortcut_override = Callable()
	check_contains(FileAccess.get_file_as_string(original.path_join("launcher/project.godot")), "handover_stub.tscn", "on_start healed the original")
	client.free()


func test_nothing_is_healed_unless_the_confirmed_selected_version_runs() -> void:
	var world: Dictionary = _world("heal-c")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	var log_path: String = world["log"]
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.9"), log_path, true).size(), 0, "not the selected version")
	check_equal(UpdateOriginalHeal.run(store, original, log_path, true).size(), 0, "a portable folder heals nothing")
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11"), log_path, true).size(), 0, "an unconfirmed version heals nothing")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot")), PROJECT_TEXT, "the original folder is untouched")


func test_a_folder_that_is_not_ours_is_left_alone() -> void:
	var world: Dictionary = _world("heal-d")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	var odd: String = "[application]\nconfig/name=\"EAWR Mods\"\nrun/main_scene=\"res://somewhere_else.tscn\"\n"
	_write(original.path_join("launcher/project.godot"), odd)
	check_equal(_first_start(world).size(), 0, "an unknown start scene is not patched")
	check_equal(FileAccess.get_file_as_string(original.path_join("launcher/project.godot")), odd, "unchanged")
	check(not FileAccess.file_exists(original.path_join("launcher/project.godot.before-handover")), "no backup written")
	DirAccess.remove_absolute(original.path_join("EAWR Mods.exe"))
	_write(original.path_join("launcher/project.godot"), PROJECT_TEXT)
	store.set_heal_target(original)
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
	store.confirm("0.3.11")
	DirAccess.make_dir_recursive_absolute(action.get_base_dir())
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

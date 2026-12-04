extends "res://tests/test_update_original_heal.gd"
## Migration from older already-managed installs.


func test_managed_update_recovers_the_previously_healed_original() -> void:
	var world: Dictionary = _world("heal-managed-legacy")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	# Model the older launcher's first update: it healed the original and cleared the pending target.
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.HEALED, "older update installed handover")
	store.set_heal_target("")
	var log_path: String = world["log"]
	_write(log_path, "starting %s\nstarting %s\nstarting %s\n" % [_engine(original),
		_engine(store.version_dir("0.3.9")), _engine(store.version_dir("0.3.11"))])
	var old_shortcut: String = str(world["base"]).path_join("desktop/EAWR Mods.lnk")
	var new_shortcut: String = str(world["base"]).path_join("desktop/Revised Launcher.lnk")
	_write(old_shortcut, "owned shortcut")
	var shortcut_calls: Array[String] = []
	UpdateOriginalHeal.shortcut_override = func(target: String) -> bool:
		shortcut_calls.append(target)
		_write(new_shortcut, target)
		return DirAccess.remove_absolute(old_shortcut) == OK
	store.confirm("0.3.11")
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11"), log_path, true),
		PackedStringArray([original]), "managed update migrated its original")
	UpdateOriginalHeal.shortcut_override = Callable()
	check_equal(shortcut_calls, [original.path_join("Revised Launcher.exe")] as Array[String], "shortcut migrated")
	check(not FileAccess.file_exists(old_shortcut), "old shortcut retired")
	check_equal(FileAccess.get_file_as_string(new_shortcut), original.path_join("Revised Launcher.exe"), "new shortcut targets new starter")
	check(not FileAccess.file_exists(original.path_join("EAWR Mods.exe")), "old starter retired")
	check(FileAccess.file_exists(original.path_join("Revised Launcher.exe")), "new starter present")
	check_equal(store.original_folder(), original, "original retained for later updates")


func test_already_migrated_original_is_a_no_op() -> void:
	var world: Dictionary = _world("heal-managed-done")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.HEALED, "older update installed handover")
	DirAccess.remove_absolute(original.path_join("EAWR Mods.exe"))
	_write(original.path_join("Revised Launcher.exe"), "new stub")
	store.set_original_folder(original)
	var before: PackedByteArray = FileAccess.get_file_as_bytes(original.path_join("launcher/project.godot"))
	var calls: Array[String] = []
	UpdateOriginalHeal.shortcut_override = func(target: String) -> bool:
		calls.append(target)
		return true
	store.confirm("0.3.11")
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11"), str(world["log"]), false).size(), 0, "already migrated is a no-op")
	UpdateOriginalHeal.shortcut_override = Callable()
	check(calls.is_empty(), "shortcut is not touched again")
	check_equal(FileAccess.get_file_as_bytes(original.path_join("launcher/project.godot")), before, "project unchanged")


func test_original_start_recovers_after_the_old_log_was_rotated() -> void:
	var world: Dictionary = _world("heal-managed-rotated")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.HEALED, "older update installed handover")
	store.confirm("0.3.11")
	UpdateOriginalHeal.shortcut_override = func(_target: String) -> bool: return true
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11"), str(world["log"]), false),
		PackedStringArray([original]), "starting the original locates it on an already-confirmed managed start")
	UpdateOriginalHeal.shortcut_override = Callable()
	check(not FileAccess.file_exists(original.path_join("EAWR Mods.exe")), "old starter retired")


func test_remembered_original_migrates_without_a_log() -> void:
	var world: Dictionary = _world("heal-managed-remembered")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.HEALED, "older update installed handover")
	store.set_original_folder(original)
	store.confirm("0.3.11")
	UpdateOriginalHeal.shortcut_override = func(_target: String) -> bool: return true
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11"), "", false), PackedStringArray([original]),
		"remembered original migrates without a log")
	UpdateOriginalHeal.shortcut_override = Callable()
	check(not FileAccess.file_exists(original.path_join("EAWR Mods.exe")), "old starter retired")


func test_stale_remembered_folder_does_not_hide_the_current_original() -> void:
	var world: Dictionary = _world("heal-managed-stale")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.HEALED, "older update installed handover")
	store.set_original_folder(str(world["base"]).path_join("moved-away"))
	var log_path: String = world["log"]
	_write(log_path, "starting %s\nstarting %s\nstarting %s\n" % [_engine(original),
		_engine(store.version_dir("0.3.9")), _engine(store.version_dir("0.3.11"))])
	store.confirm("0.3.11")
	UpdateOriginalHeal.shortcut_override = func(_target: String) -> bool: return true
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11"), log_path, true), PackedStringArray([original]),
		"current original replaces stale remembered folder")
	UpdateOriginalHeal.shortcut_override = Callable()
	check_equal(store.original_folder(), original, "current original remembered")


func test_rotated_log_without_original_is_a_no_op() -> void:
	var world: Dictionary = _world("heal-managed-no-origin")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.HEALED, "older update installed handover")
	var log_path: String = world["log"]
	_write(log_path, "starting %s\nstarting %s\n" % [_engine(store.version_dir("0.3.9")),
		_engine(store.version_dir("0.3.11"))])
	store.confirm("0.3.11")
	check_equal(UpdateOriginalHeal.run(store, store.version_dir("0.3.11"), log_path, true).size(), 0, "no recoverable original: no-op")
	check(FileAccess.file_exists(original.path_join("EAWR Mods.exe")), "unidentified original untouched")
	check_equal(store.heal_target(), "", "no retry or error for an unknown original")


func test_recovery_does_not_skip_an_unrelated_intervening_folder() -> void:
	var world: Dictionary = _world("heal-managed-other")
	var store: UpdateStore = world["store"]
	var original: String = world["original"]
	check_equal(UpdateOriginalHeal.heal_folder(original), UpdateOriginalHeal.Result.HEALED, "older update installed handover")
	var other: String = _original(str(world["base"]), "unrelated")
	var log_path: String = world["log"]
	_write(log_path, "starting %s\nstarting %s\nstarting %s\nstarting %s\n" % [_engine(original), _engine(other),
		_engine(store.version_dir("0.3.9")), _engine(store.version_dir("0.3.11"))])
	check_equal(UpdateOriginalHeal.previous_healed_original(log_path, store.versions_dir()), "", "does not skip unrelated folder")


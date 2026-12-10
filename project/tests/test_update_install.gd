extends TestCase
## Extraction + per-file verification, the version pointer (switch, rollback, crash recovery, cleanup) and the
## restart arguments. Everything happens in temporary folders under user://.


func _staged(name: String) -> Dictionary:
	var base: String = UpdateFixture.temp_dir(name)
	var tree: Dictionary = UpdateFixture.files()
	var zip: String = base.path_join(UpdateFixture.ARCHIVE)
	UpdateFixture.write_zip(zip, tree)
	return {"base": base, "tree": tree, "zip": zip, "manifest": UpdateFixture.manifest(tree, zip)}


func test_extract_and_verify_every_file() -> void:
	var fixture: Dictionary = _staged("stage-ok")
	var manifest: Dictionary = fixture["manifest"]
	var target: String = str(fixture["base"]).path_join("out")
	check(UpdateData.flag(UpdateStage.check_archive(str(fixture["zip"]), manifest)["ok"]), "archive hash matches")
	var result: Dictionary = UpdateStage.extract_and_verify(str(fixture["zip"]), manifest, target)
	check(UpdateData.flag(result["ok"]), "extracted: " + str(result["error"]))
	check_equal(FileAccess.get_file_as_string(target.path_join("launcher/src/main.gd")), "extends Control", "content")
	check_equal(UpdateStage.list_files(target).size(), UpdateData.dict(fixture["tree"]).size(), "no extra files")


func test_archive_hash_or_size_mismatch() -> void:
	var fixture: Dictionary = _staged("stage-hash")
	var manifest: Dictionary = fixture["manifest"]
	UpdateData.dict(manifest["archive"])["sha256"] = "a".repeat(64)
	check(not UpdateData.flag(UpdateStage.check_archive(str(fixture["zip"]), manifest)["ok"]), "wrong archive hash refused")
	manifest = UpdateFixture.manifest(UpdateData.dict(fixture["tree"]), str(fixture["zip"]))
	UpdateData.dict(manifest["archive"])["size"] = UpdateData.integer(UpdateData.dict(manifest["archive"])["size"]) + 1
	check(not UpdateData.flag(UpdateStage.check_archive(str(fixture["zip"]), manifest)["ok"]), "wrong archive size refused")


func test_one_flipped_file_hash_fails_and_cleans_up() -> void:
	var fixture: Dictionary = _staged("stage-flip")
	var manifest: Dictionary = fixture["manifest"]
	UpdateData.dict(UpdateData.list(manifest["files"])[2])["sha256"] = "b".repeat(64)
	var target: String = str(fixture["base"]).path_join("out")
	check(not UpdateData.flag(UpdateStage.extract_and_verify(str(fixture["zip"]), manifest, target)["ok"]), "per-file hash mismatch refused")
	check(not DirAccess.dir_exists_absolute(target), "failed staging folder removed")


func test_unlisted_and_unsafe_entries_refused() -> void:
	var fixture: Dictionary = _staged("stage-extra")
	var tree: Dictionary = UpdateData.dict(fixture["tree"]).duplicate()
	var manifest: Dictionary = fixture["manifest"]
	tree["extra.txt"] = "not in the manifest"
	var zip: String = str(fixture["base"]).path_join("extra.zip")
	UpdateFixture.write_zip(zip, tree)
	check(not UpdateData.flag(UpdateStage.extract_and_verify(zip, manifest, str(fixture["base"]).path_join("o1"))["ok"]), "unlisted file refused")
	var slip: Dictionary = UpdateData.dict(fixture["tree"]).duplicate()
	slip["../escape.txt"] = "x"
	zip = str(fixture["base"]).path_join("slip.zip")
	UpdateFixture.write_zip(zip, slip)
	check(not UpdateData.flag(UpdateStage.extract_and_verify(zip, manifest, str(fixture["base"]).path_join("o2"))["ok"]), "zip slip refused")
	check(not FileAccess.file_exists(str(fixture["base"]).path_join("escape.txt")), "nothing written outside")
	var missing: Dictionary = UpdateData.dict(fixture["tree"]).duplicate()
	missing.erase("EAWR.exe")
	zip = str(fixture["base"]).path_join("missing.zip")
	UpdateFixture.write_zip(zip, missing)
	check(not UpdateData.flag(UpdateStage.extract_and_verify(zip, manifest, str(fixture["base"]).path_join("o3"))["ok"]), "missing file refused")
	zip = str(fixture["base"]).path_join("flat.zip")
	UpdateFixture.write_zip(zip, UpdateData.dict(fixture["tree"]), "")
	check(not UpdateData.flag(UpdateStage.extract_and_verify(zip, manifest, str(fixture["base"]).path_join("o4"))["ok"]), "files outside a top folder refused")


func _store_with(name: String, versions: PackedStringArray) -> UpdateStore:
	var store: UpdateStore = UpdateStore.new(UpdateFixture.temp_dir(name))
	DirAccess.make_dir_recursive_absolute(store.versions_dir())
	for version: String in versions:
		DirAccess.make_dir_recursive_absolute(store.version_dir(version))
		store.mark_verified(version, "m")
	return store


func test_activate_and_confirm() -> void:
	var store: UpdateStore = _store_with("store-a", ["0.3.1", "0.3.2"])
	check_equal(store.resolve().size(), 0, "with no pointer a folder that never came up is not used")
	store.confirm("0.3.1")
	check_equal(store.resolve()["version"], "0.3.1", "with no pointer the newest folder that came up is used")
	check(store.activate("0.3.1", "b1"), "first activation")
	check(store.activate("0.3.2", "b2"), "second activation")
	check_equal(store.resolve()["version"], "0.3.2", "current is the newest")
	check_equal(store.read_pointer("previous.json")["version"], "0.3.1", "N-1 kept")
	check_equal(store.pending_confirm(), "0.3.2", "new version is on probation")
	store.confirm("0.3.2")
	check_equal(store.pending_confirm(), "", "confirmed")
	check(not store.activate("9.9.9", "x"), "an unverified version cannot be selected")
	check_equal(store.resolve()["version"], "0.3.2", "refused activation changes nothing")


func test_torn_or_hostile_pointer_selects_nothing() -> void:
	var store: UpdateStore = _store_with("store-b", ["0.3.1", "0.3.2"])
	store.activate("0.3.1", "b1")
	store.activate("0.3.2", "b2")
	var file: FileAccess = FileAccess.open(store.root.path_join("current.json"), FileAccess.WRITE)
	file.store_string('{"version": "0.3.2", "bui')
	file.close()
	var resolved: Dictionary = store.resolve()
	check_equal(resolved["version"], "0.3.1", "a torn current.json falls back to the previous version")
	check(str(resolved["note"]).contains("did not complete"), "the fall-back is explained")
	file = FileAccess.open(store.root.path_join("current.json"), FileAccess.WRITE)
	file.store_string('{"version": "../../etc", "build_id": "x"}')
	file.close()
	check(store.read_pointer("current.json").is_empty(), "a traversal name is never a pointer")
	DirAccess.remove_absolute(store.version_dir("0.3.2").path_join(UpdateStore.VERIFIED))
	file = FileAccess.open(store.root.path_join("current.json"), FileAccess.WRITE)
	file.store_string('{"version": "0.3.2", "build_id": "x"}')
	file.close()
	check_equal(store.resolve()["version"], "0.3.1", "an unverified folder is never selected")


func test_crash_before_pointer_write_keeps_old_version() -> void:
	var store: UpdateStore = _store_with("store-c", ["0.3.1", "0.3.2"])
	store.activate("0.3.1", "b1")
	# A crash between the journal entry and the pointer write leaves the journal set and current.json untouched.
	var state: Dictionary = store.read_state()
	state["journal"] = {"op": "switch", "from": "0.3.1", "to": "0.3.2"}
	store.write_state(state)
	var leftover: FileAccess = FileAccess.open(store.root.path_join("current.json.tmp"), FileAccess.WRITE)
	leftover.store_string("{")
	leftover.close()
	check_equal(store.resolve()["version"], "0.3.1", "the old version is still selected after the crash")


func test_cleanup_keeps_current_and_previous_only() -> void:
	var store: UpdateStore = _store_with("store-d", ["0.3.0", "0.3.1", "0.3.2"])
	DirAccess.make_dir_recursive_absolute(store.versions_dir().path_join("0.3.3.new"))
	store.activate("0.3.1", "b1")
	store.activate("0.3.2", "b2")
	DirAccess.make_dir_recursive_absolute(store.version_dir("0.2.9"))
	store.mark_verified("0.2.9", "m")
	store.confirm("0.3.2")
	var removed: PackedStringArray = store.cleanup(PackedStringArray(["0.2.9"]))
	check(removed.has("0.3.0") and removed.has("0.3.3.new"), "old and half-extracted folders removed")
	check(store.is_verified("0.2.9"), "an explicitly kept (running) version stays")
	check(store.is_verified("0.3.1") and store.is_verified("0.3.2"), "current and N-1 kept")
	check(FileAccess.file_exists(store.root.path_join("current.json")), "pointers untouched")


func _exists(store: UpdateStore, name: String) -> bool:
	return DirAccess.dir_exists_absolute(store.version_dir(name))


func test_three_versions_keep_two() -> void:
	var store: UpdateStore = _store_with("store-r1", ["0.3.1", "0.3.2", "0.3.3"])
	store.activate("0.3.1", "b1")
	store.activate("0.3.2", "b2")
	store.activate("0.3.3", "b3")
	store.confirm("0.3.3")
	var removed: PackedStringArray = store.cleanup(PackedStringArray(["0.3.3"]))
	check_equal(removed, PackedStringArray(["0.3.1"]), "only the oldest goes")
	check(_exists(store, "0.3.2") and _exists(store, "0.3.3"), "current + N-1 kept")
	check(not _exists(store, "0.3.1"), "older than N-1 removed")


func test_unconfirmed_update_keeps_everything() -> void:
	var store: UpdateStore = _store_with("store-r2", ["0.3.1", "0.3.2", "0.3.3"])
	store.activate("0.3.1", "b1")
	store.activate("0.3.2", "b2")
	store.activate("0.3.3", "b3")
	check_equal(store.pending_confirm(), "0.3.3", "the new version is unconfirmed")
	check_equal(store.cleanup(PackedStringArray(["0.3.3"])).size(), 0, "nothing removed while unconfirmed")
	check(_exists(store, "0.3.1") and _exists(store, "0.3.2") and _exists(store, "0.3.3"), "all three folders stay")
	var no_pointer: UpdateStore = _store_with("store-r2b", ["0.3.1", "0.3.2"])
	check_equal(no_pointer.cleanup().size(), 0, "no valid current pointer, nothing removed")


func test_unknown_folders_and_waiting_update_untouched() -> void:
	var store: UpdateStore = _store_with("store-r3", ["0.3.0", "0.3.1", "0.3.2", "0.3.4"])
	DirAccess.make_dir_recursive_absolute(store.versions_dir().path_join("my-notes"))
	DirAccess.make_dir_recursive_absolute(store.versions_dir().path_join("0.3.0.bak"))
	DirAccess.make_dir_recursive_absolute(store.versions_dir().path_join("0.3.5.new"))
	store.activate("0.3.1", "b1")
	store.activate("0.3.2", "b2")
	store.confirm("0.3.2")
	var removed: PackedStringArray = store.cleanup()
	check(removed.has("0.3.0") and removed.has("0.3.5.new"), "old version and extraction leftover removed")
	check(_exists(store, "my-notes") and _exists(store, "0.3.0.bak"), "unknown folders untouched")
	check(_exists(store, "0.3.4"), "a verified update newer than current (waiting to install) stays")
	check(_exists(store, "0.3.1") and _exists(store, "0.3.2"), "current + N-1 stay")


func test_first_run_prune_of_old_folders() -> void:
	var store: UpdateStore = _store_with("store-r4", ["0.2.0", "0.2.1", "0.3.1", "0.3.2"])
	store.activate("0.3.1", "b1")
	store.activate("0.3.2", "b2")
	store.confirm("0.3.2")
	check_equal(store.cleanup().size(), 2, "the two leftovers of earlier updates go on the first run")
	check_equal(store.cleanup().size(), 0, "a second run has nothing to do")
	check(_exists(store, "0.3.1") and _exists(store, "0.3.2"), "current + N-1 stay")


func test_crash_recovery_with_only_n_minus_1() -> void:
	var store: UpdateStore = _store_with("store-r5", ["0.3.1", "0.3.2", "0.3.3"])
	store.activate("0.3.1", "b1")
	store.activate("0.3.2", "b2")
	store.confirm("0.3.2")
	store.cleanup()
	store.activate("0.3.3", "b3")
	# The new version does not start: the helper puts previous.json back as current.json.
	var previous: String = FileAccess.get_file_as_string(store.root.path_join("previous.json"))
	var file: FileAccess = FileAccess.open(store.root.path_join("current.json"), FileAccess.WRITE)
	file.store_string(previous)
	file.close()
	check_equal(store.resolve()["version"], "0.3.2", "the last good version starts again")
	check(store.is_verified("0.3.2"), "its folder is intact")
	store.confirm("0.3.2")
	check_equal(store.cleanup(PackedStringArray(["0.3.2"])).size(), 0, "after recovery nothing else is lost")


func test_running_version_and_handoff_count() -> void:
	var store: UpdateStore = _store_with("store-e", ["0.3.2"])
	check_equal(store.running_version(store.version_dir("0.3.2")), "0.3.2", "a managed folder is recognised")
	check_equal(store.running_version(store.root.path_join("elsewhere")), "", "a portable folder is not managed")
	check_equal(store.note_handoff("0.3.2"), 1, "first hand-off")
	check_equal(store.note_handoff("0.3.2"), 2, "second hand-off")
	check_equal(store.note_handoff("0.3.3"), 1, "counted per version")
	store.activate("0.3.2", "b")
	check_equal(store.note_handoff("0.3.2"), 1, "Install starts the count again")
	store.confirm("0.3.2")
	check_equal(store.note_handoff("0.3.2"), 1, "confirmation resets the count")
	check(store.is_confirmed("0.3.2"), "and marks the folder as one that works")


func test_restart_arguments_move_into_the_new_version() -> void:
	var old_root: String = "/games/EAWR"
	var args: PackedStringArray = ["--path", "launcher", "--", "--eawr-mods-service", "/games/EAWR/eawr_mods_service.exe",
		"--eawr-game-root", "/steam/common/Empire", "--quit-after-frames", "0"]
	var result: PackedStringArray = UpdateApply.relaunch_arguments(args, old_root, "/data/versions/0.3.2")
	check_equal(result[0], "--path", "launcher path first")
	check_equal(result[1], "/data/versions/0.3.2/launcher", "launcher of the new version")
	check(result.has("/data/versions/0.3.2/eawr_mods_service.exe"), "service moved into the new version")
	check(result.has("/steam/common/Empire"), "the Steam game folder is left alone")
	check_equal(result.count("--path"), 1, "only one --path")
	var helper: PackedStringArray = UpdateApply.helper_arguments("/data", 42, "/g/godot", ["--path", "n"], ["--path", "o"])
	check(helper.has("--wait-pid") and helper.has("42") and helper.has("--old-exe"), "helper arguments name the wait pid and the fallback")


func test_prune_never_follows_a_link_out_of_a_version_folder() -> void:
	var store: UpdateStore = _store_with("store-link", ["0.2.0", "0.3.1", "0.3.2"])
	var outside: String = UpdateFixture.temp_dir("store-link-outside")
	var keep_file: FileAccess = FileAccess.open(outside.path_join("mods.txt"), FileAccess.WRITE)
	keep_file.store_string("player data")
	keep_file.close()
	DirAccess.make_dir_recursive_absolute(outside.path_join("sub"))
	var link: String = store.version_dir("0.2.0").path_join("mods-link")
	if not LinkMaker.make(link, outside):
		print("SKIP test_prune_never_follows_a_link_out_of_a_version_folder: this platform cannot make a directory link")
		return
	check(UpdateStore.is_link(link), "the test link is recognised as a link")
	store.activate("0.3.1", "b1")
	store.activate("0.3.2", "b2")
	store.confirm("0.3.2")
	check(store.cleanup().has("0.2.0"), "the old version folder is pruned")
	check(not DirAccess.dir_exists_absolute(store.version_dir("0.2.0")), "the version folder and the link are gone")
	check(DirAccess.dir_exists_absolute(outside.path_join("sub")), "the folder the link pointed at still exists")
	check_equal(FileAccess.get_file_as_string(outside.path_join("mods.txt")), "player data", "its files are untouched")


func test_prune_never_follows_a_linked_versions_folder() -> void:
	var outside: UpdateStore = _store_with("store-linked-target", ["0.2.0", "0.3.1", "0.3.2"])
	var marker: FileAccess = FileAccess.open(outside.version_dir("0.2.0").path_join("mods.txt"), FileAccess.WRITE)
	marker.store_string("player data")
	marker.close()
	var store: UpdateStore = UpdateStore.new(UpdateFixture.temp_dir("store-linked-versions"))
	DirAccess.make_dir_recursive_absolute(store.root)
	if not LinkMaker.make(store.versions_dir(), outside.versions_dir()):
		print("SKIP test_prune_never_follows_a_linked_versions_folder: this platform cannot make a directory link")
		return
	check(UpdateStore.is_link(store.versions_dir()), "the linked versions folder is recognised as a link")
	store.activate("0.3.1", "b1")
	store.activate("0.3.2", "b2")
	store.confirm("0.3.2")
	check_equal(store.cleanup().size(), 0, "nothing is pruned through a linked versions folder")
	check(DirAccess.dir_exists_absolute(outside.version_dir("0.2.0")), "the old version folder in the link target stays")
	check_equal(FileAccess.get_file_as_string(outside.version_dir("0.2.0").path_join("mods.txt")), "player data", "its files are untouched")


func test_remove_version_tree_refuses_paths_outside_versions() -> void:
	var store: UpdateStore = _store_with("store-outside", ["0.3.1"])
	var other: String = store.root.path_join("elsewhere")
	DirAccess.make_dir_recursive_absolute(other)
	check(not store.remove_version_tree(other), "a sibling of versions/ is refused")
	check(not store.remove_version_tree(store.versions_dir().path_join("..").path_join("elsewhere")), "a .. path is refused")
	check(not store.remove_version_tree(store.versions_dir()), "versions/ itself is refused")
	check(not store.remove_version_tree(store.version_dir("0.3.1").path_join("deeper")), "a nested path is refused")
	check(DirAccess.dir_exists_absolute(other) and store.is_verified("0.3.1"), "nothing was removed")
	check(store.remove_version_tree(store.version_dir("0.3.1")), "a direct child of versions/ is removed")

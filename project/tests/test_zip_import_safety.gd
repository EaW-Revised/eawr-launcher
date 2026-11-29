extends TestCase
## Add from zip, the review fixes: size / ratio / disk guards, Windows device names, the rule that the user's existing mod
## is never lost, and cancelling half way. Everything happens in temporary folders under user://.

var _base: String = ""


func _dir(name: String) -> String:
	_base = ProjectSettings.globalize_path("user://zip-safety-test-" + name)
	UpdateStore.remove_tree(_base)
	DirAccess.make_dir_recursive_absolute(_base)
	return _base


func _zip(file_name: String, entries: Array[Dictionary]) -> String:
	var path: String = _base.path_join(file_name)
	ZipFixture.write(path, entries)
	return path


func _file(name: String, data: String = "x") -> Dictionary:
	return {"name": name, "data": data}


func _refused(file_name: String, entries: Array[Dictionary], message: String) -> void:
	var plan: Dictionary = ZipModCheck.check(_zip(file_name, entries))
	check(not UpdateData.flag(plan["ok"]), "%s is refused" % message)


func _plan_for(zip: String) -> Dictionary:
	var plan: Dictionary = ZipModCheck.check(zip)
	check(UpdateData.flag(plan["ok"]), "the zip itself is accepted: " + str(plan["error"]))
	return plan


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _folders(mods: String) -> Array:
	var found: Array = Array(DirAccess.get_directories_at(mods))
	found.sort()
	return found


func test_more_than_8_gb_in_total_is_refused() -> void:
	_dir("total")
	var rows: Array[Dictionary] = []
	for index: int in 9:
		rows.append({"name": "Data/f%d.bin" % index, "data": "x", "declared": 1073741824, "declared_compressed": 30000000})
	var plan: Dictionary = ZipModCheck.check(_zip("big.zip", rows))
	check(not UpdateData.flag(plan["ok"]), "9 files of 1 GB are refused")
	check_contains(str(plan["error"]), "8 GB", "the reason names the cap")


func test_more_than_20000_entries_are_refused() -> void:
	_dir("count")
	var rows: Array[Dictionary] = []
	for index: int in 20001:
		rows.append({"name": "Data/f%d.x" % index})
	var plan: Dictionary = ZipModCheck.check(_zip("many.zip", rows))
	check(not UpdateData.flag(plan["ok"]), "20001 entries are refused")
	check_contains(str(plan["error"]), "20000", "the reason names the cap")


func test_a_high_compression_ratio_is_refused_per_file_and_in_total() -> void:
	_dir("ratio")
	var bomb: Dictionary = ZipModCheck.check(_zip("a.zip", [{"name": "Data/zeros.bin", "data": "x", "declared": 50000000, "declared_compressed": 100}]))
	check(not UpdateData.flag(bomb["ok"]), "one 50 MB file in 100 bytes is refused")
	check_contains(str(bomb["error"]), "compress", "the reason names the ratio")
	var rows: Array[Dictionary] = []
	for index: int in 200:
		rows.append({"name": "Data/f%d.x" % index, "data": "x", "declared": 900000, "declared_compressed": 1000})
	var many: Dictionary = ZipModCheck.check(_zip("b.zip", rows))
	check(not UpdateData.flag(many["ok"]), "many small files that add up to a bomb are refused in total")
	check_contains(str(many["error"]), "compress", "the total ratio is named")
	var fair: Dictionary = ZipModCheck.check(_zip("c.zip", [{"name": "Data/a.xml", "data": "x", "declared": 30000000, "declared_compressed": 1000000}]))
	check(UpdateData.flag(fair["ok"]), "30:1 is a normal ratio: " + str(fair["error"]))


func test_not_enough_free_disk_space_writes_nothing() -> void:
	var mods: String = _dir("space").path_join("Mods")
	DirAccess.make_dir_recursive_absolute(mods.path_join("Other"))
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml", "hello")])
	ZipModImport.space_probe = func(_dir_path: String) -> int: return 1000
	var done: Dictionary = ZipModImport.install(_plan_for(zip), zip, mods, "")
	ZipModImport.space_probe = Callable()
	check(not UpdateData.flag(done["ok"]), "refused for lack of space")
	check_contains(str(done["error"]), "disk space", "the reason says why")
	check_equal(_folders(mods), ["Other"], "nothing was written, not even a staging folder")
	var roomy: Dictionary = ZipModImport.install(_plan_for(zip), zip, mods, "")
	check(UpdateData.flag(roomy["ok"]), "with the real free space it installs: " + str(roomy["error"]))


func test_sizes_must_match_the_directory_and_the_running_count_is_enforced() -> void:
	var mods: String = _dir("sizes").path_join("Mods")
	var over: String = _zip("over.zip", [{"name": "Data/a.xml", "data": "abc", "declared": 10}])
	check(not UpdateData.flag(ZipModImport.install(_plan_for(over), over, mods, "")["ok"]), "a file smaller than declared is refused")
	var under: String = _zip("under.zip", [{"name": "Data/a.xml", "data": "abc", "declared": 1}])
	var short: Dictionary = ZipModImport.install(_plan_for(under), under, mods, "")
	var written: String = mods.path_join("under/Data/a.xml")
	check(not UpdateData.flag(short["ok"]) or FileAccess.get_file_as_bytes(written).size() <= 1, "never more bytes than declared")
	var lying: String = _zip("lying.zip", [_file("Data/a.xml", "abc"), _file("Data/b.xml", "abc")])
	var plan: Dictionary = _plan_for(lying)
	plan["total"] = 4
	var done: Dictionary = ZipModImport.install(plan, lying, mods, "")
	check(not UpdateData.flag(done["ok"]), "bytes written beyond the declared total abort the unpack")
	check(not DirAccess.dir_exists_absolute(mods.path_join("lying")), "and no mod folder exists")
	check(_folders(mods).filter(func(name: String) -> bool: return name.begins_with(".eawr")).is_empty(), "the staging folder is gone")


func test_windows_device_names_and_trailing_dots_are_refused() -> void:
	_dir("reserved")
	var bad: Array[String] = ["Data/nul.txt", "Data/CON", "Data/com9.x", "Data/LPT7", "Data/Aux.tar.gz", "Data/sub/PRN ", "Data/conin$", "nul.txt"]
	for index: int in bad.size():
		_refused("r%d.zip" % index, [_file("Data/a.xml"), _file(bad[index])], bad[index])
	_refused("dot1.zip", [_file("Data/a.xml"), _file("Data/a.")], "a name ending in a dot")
	_refused("dot2.zip", [_file("Data/a.xml"), _file("Data/dir./x.xml")], "a folder ending in a dot")
	check_equal(ZipModCheck._clean_name("con"), "", "a zip named after a device would give a mod folder called CON")
	check_equal(ZipModCheck._clean_name("Nul.v2"), "", "also with an extension")
	check_equal(ZipModCheck._clean_name("Cone"), "Cone", "an ordinary name is kept")
	_refused("n.zip", [_file("CON/Data/a.xml")], "a mod folder called CON")
	_refused("n2.zip", [_file("com1.mod/Data/a.xml")], "a mod folder called com1.mod")
	check(UpdateData.flag(ZipModCheck.check(_zip("ok.zip", [_file("Data/console.xml"), _file("Data/nulled.txt")]))["ok"]), "names that only start like a device are fine")


func test_nul_bytes_and_unc_paths_are_refused() -> void:
	_dir("nul")
	var raw: PackedByteArray = "Data/a".to_utf8_buffer()
	raw.append(0)
	raw.append_array("b.xml".to_utf8_buffer())
	_refused("nulbyte.zip", [_file("Data/a.xml"), {"name": "x", "raw_name": raw}], "a NUL byte in a name")
	_refused("unc.zip", [_file("Data/a.xml"), _file("//server/share/x.xml")], "a UNC path")


func test_a_file_called_data_is_not_a_mod() -> void:
	_dir("datafile")
	_refused("a.zip", [_file("Data"), _file("readme.txt")], "a plain file named Data")


func test_a_path_past_the_windows_limit_is_refused_before_writing() -> void:
	var mods: String = _dir("long").path_join("Mods")
	var zip: String = _zip("RaW.zip", [_file("Data/" + "a".repeat(190))])
	var done: Dictionary = ZipModImport.install(_plan_for(zip), zip, mods, "")
	check(not UpdateData.flag(done["ok"]), "too long for Windows")
	check_contains(str(done["error"]), "too long", "the reason says why")
	check(not DirAccess.dir_exists_absolute(mods.path_join("RaW")), "nothing was written")


## RULE: the user's existing mod is never lost. Replace sets it aside, and if the new one cannot be moved in, it comes back.
func test_replace_puts_the_old_copy_back_when_the_move_fails() -> void:
	var mods: String = _dir("rollback").path_join("Mods")
	_write(mods.path_join("RaW/Data/old.xml"), "old")
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml", "new")])
	ZipModImport.fail_move = true
	var done: Dictionary = ZipModImport.install(_plan_for(zip), zip, mods, ZipModImport.REPLACE)
	ZipModImport.fail_move = false
	check(not UpdateData.flag(done["ok"]), "the move failed")
	check_equal(FileAccess.get_file_as_string(mods.path_join("RaW/Data/old.xml")), "old", "the old copy is back, complete")
	check(not FileAccess.file_exists(mods.path_join("RaW/Data/a.xml")), "and the new one is not mixed into it")
	check_equal(_folders(mods), ["RaW"], "no staging or old-copy folder left")


func test_a_failed_unpack_leaves_the_old_copy_untouched() -> void:
	var mods: String = _dir("replace-fail").path_join("Mods")
	_write(mods.path_join("RaW/Data/old.xml"), "old")
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml", "abc"), _file("Data/a.xml/b.txt")])
	var done: Dictionary = ZipModImport.install(_plan_for(zip), zip, mods, ZipModImport.REPLACE)
	check(not UpdateData.flag(done["ok"]), "the unpack failed")
	check_equal(FileAccess.get_file_as_string(mods.path_join("RaW/Data/old.xml")), "old", "the old copy was never touched")
	check_equal(_folders(mods), ["RaW"], "only the old copy is there")


func test_an_interrupted_replace_is_restored_next_time_never_deleted() -> void:
	var mods: String = _dir("recover").path_join("Mods")
	_write(mods.path_join(ZipModImport.OLD_COPY + "42-RaW/Data/old.xml"), "old")
	var zip: String = _zip("Other.zip", [_file("Data/a.xml")])
	check(UpdateData.flag(ZipModImport.install(_plan_for(zip), zip, mods, "")["ok"]), "an unrelated install runs")
	check_equal(FileAccess.get_file_as_string(mods.path_join("RaW/Data/old.xml")), "old", "the set-aside mod is back under its own name")
	_write(mods.path_join(ZipModImport.OLD_COPY + "43-Third/Data/keep.xml"), "kept")
	_write(mods.path_join("Third/Data/new.xml"), "new")
	var again: String = _zip("Fourth.zip", [_file("Data/a.xml")])
	check(UpdateData.flag(ZipModImport.install(_plan_for(again), again, mods, "")["ok"]), "another install runs")
	check_equal(FileAccess.get_file_as_string(mods.path_join(ZipModImport.OLD_COPY + "43-Third/Data/keep.xml")), "kept",
		"a set-aside copy whose name is taken is left alone, not deleted")
	check_equal(FileAccess.get_file_as_string(mods.path_join("Third/Data/new.xml")), "new", "and the mod in place is untouched")


func test_only_abandoned_staging_folders_are_removed() -> void:
	var mods: String = _dir("staging").path_join("Mods")
	_write(mods.path_join(ZipModImport.STAGING + "1/Data/a.xml"), "half")
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml")])
	check(UpdateData.flag(ZipModImport.install(_plan_for(zip), zip, mods, "")["ok"]), "installed")
	check(DirAccess.dir_exists_absolute(mods.path_join(ZipModImport.STAGING + "1")), "a fresh staging folder (maybe another launcher's) stays")
	ZipModImport.stale_seconds = -1.0
	var again: String = _zip("Two.zip", [_file("Data/a.xml")])
	ZipModImport.install(_plan_for(again), again, mods, "")
	ZipModImport.stale_seconds = 86400.0
	check(not DirAccess.dir_exists_absolute(mods.path_join(ZipModImport.STAGING + "1")), "an abandoned one is removed")


func test_cancel_mid_way_leaves_nothing_and_the_old_copy_stays() -> void:
	var mods: String = _dir("cancel").path_join("Mods")
	_write(mods.path_join("RaW/Data/old.xml"), "old")
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml", "abcde"), _file("Data/b.xml", "abcde"), _file("Data/c.xml", "abcde")])
	var job: ZipImportJob = ZipImportJob.new()
	job.cancel_after_bytes = 3
	var done: Dictionary = ZipModImport.install(_plan_for(zip), zip, mods, ZipModImport.REPLACE, job)
	check(not UpdateData.flag(done["ok"]) and UpdateData.flag(done["cancelled"]), "cancelled")
	check_contains(str(done["error"]), "Nothing was added", "the message says so")
	check_equal(_folders(mods), ["RaW"], "staging is cleaned")
	check_equal(FileAccess.get_file_as_string(mods.path_join("RaW/Data/old.xml")), "old", "the target is untouched")
	check(not FileAccess.file_exists(mods.path_join("RaW/Data/a.xml")), "nothing of the new mod is in it")
	var early: ZipImportJob = ZipImportJob.new()
	early.cancel()
	check(UpdateData.flag(ZipModImport.install(_plan_for(zip), zip, mods, ZipModImport.REPLACE, early)["cancelled"]), "cancelled before the first file")
	check_equal(_folders(mods), ["RaW"], "still only the old copy")


func test_the_job_reports_progress_and_the_thread_entry_publishes_the_result() -> void:
	var mods: String = _dir("job").path_join("Mods")
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml", "hello")])
	var job: ZipImportJob = ZipImportJob.new()
	var thread: Thread = Thread.new()
	thread.start(ZipModImport.run.bind(_plan_for(zip), zip, mods, "", job))
	thread.wait_to_finish()
	check(job.is_finished(), "finished")
	check(UpdateData.flag(job.result()["ok"]), "the result is on the job")
	check_equal(UpdateData.integer(job.progress()["done"]), 5, "bytes written are counted")
	check_equal(UpdateData.integer(job.progress()["total"]), 5, "and the total is known")

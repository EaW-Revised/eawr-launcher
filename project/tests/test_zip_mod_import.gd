extends TestCase
## Add from zip: what a zip must hold, what is refused before anything is written, name clashes (Cancel / Keep both /
## Replace) and the unpack itself. Everything happens in temporary folders under user://.

var _base: String = ""


func _dir(name: String) -> String:
	_base = ProjectSettings.globalize_path("user://zip-import-test-" + name)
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


func test_mod_at_the_zip_root_takes_the_zip_name() -> void:
	_dir("root")
	var plan: Dictionary = ZipModCheck.check(_zip("Thrawns Revenge 3.1.zip", [_file("Data/XML/a.xml"), _file("Data/Art/b.alo")]))
	check(UpdateData.flag(plan["ok"]), "accepted: " + str(plan["error"]))
	check_equal(plan["name"], "Thrawns Revenge 3.1", "folder name from the zip name")
	check_equal(UpdateData.list(plan["entries"]).size(), 2, "both files listed")


func test_mod_one_level_down_takes_the_folder_name_and_modinfo_title() -> void:
	_dir("nested")
	var info: String = JSON.stringify({"name": "Thrawn Revenge 3.1"})
	var plan: Dictionary = ZipModCheck.check(_zip("whatever.zip", [
		_file("README.txt"), {"name": "ThrawnsRevenge31/"}, _file("ThrawnsRevenge31/modinfo.json", info),
		_file("ThrawnsRevenge31/Data/XML/a.xml")]))
	check(UpdateData.flag(plan["ok"]), "accepted: " + str(plan["error"]))
	check_equal(plan["name"], "ThrawnsRevenge31", "folder name")
	check_equal(plan["title"], "Thrawn Revenge 3.1", "shown name from modinfo.json")
	for entry: Dictionary in UpdateData.list(plan["entries"]):
		check(not str(entry["rel"]).begins_with("ThrawnsRevenge31"), "paths are below the mod folder")
		check(str(entry["rel"]) != "README.txt", "files outside the mod folder are not taken")


func test_modinfo_alone_and_lower_case_data_count() -> void:
	_dir("markers")
	check(UpdateData.flag(ZipModCheck.check(_zip("a.zip", [_file("modinfo.json", "{}")]))["ok"]), "modinfo.json at the root")
	check(UpdateData.flag(ZipModCheck.check(_zip("b.zip", [_file("M/data/x.xml")]))["ok"]), "lower-case data folder one level down")


func test_zip_without_a_mod_is_refused() -> void:
	_dir("nomod")
	_refused("a.zip", [_file("docs/readme.txt"), _file("x.xml")], "no Data folder or modinfo.json")
	_refused("b.zip", [_file("One/Data/a.xml"), _file("Two/Data/b.xml")], "two mods in one zip")
	_refused("c.zip", [_file("A/B/Data/a.xml")], "a mod two levels down")


func test_unsafe_paths_are_refused() -> void:
	_dir("unsafe")
	_refused("a.zip", [_file("Data/a.xml"), _file("../evil.txt")], "a .. path")
	_refused("b.zip", [_file("Data/a.xml"), _file("Data/../../evil.txt")], "a .. inside a path")
	_refused("c.zip", [_file("/etc/evil.txt"), _file("Data/a.xml")], "an absolute path")
	_refused("d.zip", [_file("C%3A/evil.txt".uri_decode()), _file("Data/a.xml")], "a drive path")
	_refused("e.zip", [_file("Data\\a.xml")], "a backslash path")
	_refused("f.zip", [_file("Data/a.xml"), _file("Data/b. ")], "a name ending in a space")
	_refused("g.zip", [_file("Data/a.xml"), _file("Data/A.XML")], "the same file twice (case)")


func test_links_encrypted_and_special_entries_are_refused() -> void:
	_dir("special")
	_refused("link.zip", [_file("Data/a.xml"), {"name": "Data/link", "data": "/etc", "mode": 0xA1FF}], "a symlink entry")
	_refused("pipe.zip", [_file("Data/a.xml"), {"name": "Data/p", "mode": 0x11A4}], "a fifo entry")
	_refused("pw.zip", [{"name": "Data/a.xml", "data": "x", "flags": 1}], "a password protected entry")
	var plain: Dictionary = ZipModCheck.check(_zip("ok.zip", [{"name": "Data/a.xml", "data": "x", "mode": 0x81A4}, {"name": "Data/", "mode": 0x41ED}]))
	check(UpdateData.flag(plain["ok"]), "regular file and folder modes are fine")


func test_size_limits_and_garbage() -> void:
	_dir("limits")
	_refused("big.zip", [{"name": "Data/a.xml", "data": "x", "declared": 1073741825}], "one file over 1 GB")
	_refused("huge.zip", [{"name": "Data/a.xml", "data": "x", "declared": 0xFFFFFFFF}], "a zip64 size marker")
	var junk: String = _base.path_join("junk.zip")
	var file: FileAccess = FileAccess.open(junk, FileAccess.WRITE)
	file.store_string("this is not a zip")
	file.close()
	check(not UpdateData.flag(ZipModCheck.check(junk)["ok"]), "a text file is refused")
	check(not UpdateData.flag(ZipModCheck.check(_base.path_join("missing.zip"))["ok"]), "a missing file is refused")
	_refused("empty.zip", [], "an empty zip")


func test_install_writes_the_mod_and_leaves_no_staging_folder() -> void:
	var mods: String = _dir("install").path_join("corruption/Mods")
	var zip: String = _zip("RaW.zip", [_file("Data/XML/a.xml", "hello"), {"name": "Data/Empty/"}])
	var plan: Dictionary = ZipModCheck.check(zip)
	var done: Dictionary = ZipModImport.install(plan, zip, mods, "")
	check(UpdateData.flag(done["ok"]), "installed: " + str(done["error"]))
	check_equal(str(done["path"]), mods.path_join("RaW"), "result path is below the game's Mods folder")
	check_equal(FileAccess.get_file_as_string(mods.path_join("RaW/Data/XML/a.xml")), "hello", "file content")
	check(DirAccess.dir_exists_absolute(mods.path_join("RaW/Data/Empty")), "empty folder kept")
	check_equal(Array(DirAccess.get_directories_at(mods)), ["RaW"], "nothing else in Mods")
	check_equal(ZipModImport.mods_dir("Game"), "Game/corruption/Mods", "Mods folder of the game root")


func test_name_clash_is_found_without_case_and_refused_without_a_choice() -> void:
	var mods: String = _dir("clash").path_join("Mods")
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml", "new")])
	var plan: Dictionary = ZipModCheck.check(zip)
	check(UpdateData.flag(ZipModImport.install(plan, zip, mods, "")["ok"]), "first install")
	check_equal(ZipModImport.clash(mods, "raw"), "RaW", "clash ignores case")
	var again: Dictionary = ZipModImport.install(plan, zip, mods, "")
	check(not UpdateData.flag(again["ok"]), "second install without a choice is refused (Cancel)")
	check_equal(Array(DirAccess.get_directories_at(mods)), ["RaW"], "nothing was written")


func test_keep_both_suffixes_the_name() -> void:
	var mods: String = _dir("both").path_join("Mods")
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml", "new")])
	var plan: Dictionary = ZipModCheck.check(zip)
	ZipModImport.install(plan, zip, mods, "")
	var second: Dictionary = ZipModImport.install(plan, zip, mods, ZipModImport.KEEP_BOTH)
	check_equal(str(second["name"]), "RaW 2", "first free suffix")
	check_equal(str(ZipModImport.install(plan, zip, mods, ZipModImport.KEEP_BOTH)["name"]), "RaW 3", "next suffix")
	check_equal(FileAccess.get_file_as_string(mods.path_join("RaW 2/Data/a.xml")), "new", "copy is complete")


func test_replace_swaps_the_old_copy_for_the_new_one() -> void:
	var mods: String = _dir("replace").path_join("Mods")
	DirAccess.make_dir_recursive_absolute(mods.path_join("RaW/Data"))
	var old: FileAccess = FileAccess.open(mods.path_join("RaW/Data/old.xml"), FileAccess.WRITE)
	old.store_string("old")
	old.close()
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml", "new")])
	var done: Dictionary = ZipModImport.install(ZipModCheck.check(zip), zip, mods, ZipModImport.REPLACE)
	check(UpdateData.flag(done["ok"]), "replaced: " + str(done["error"]))
	check(not FileAccess.file_exists(mods.path_join("RaW/Data/old.xml")), "old file is gone")
	check_equal(FileAccess.get_file_as_string(mods.path_join("RaW/Data/a.xml")), "new", "new file is there")
	check_equal(Array(DirAccess.get_directories_at(mods)), ["RaW"], "no old-copy or staging folder left")


func test_replace_never_follows_a_link_out_of_the_old_copy() -> void:
	var mods: String = _dir("replace-link").path_join("Mods")
	var outside: String = _base.path_join("outside")
	DirAccess.make_dir_recursive_absolute(outside)
	var keep: FileAccess = FileAccess.open(outside.path_join("keep.txt"), FileAccess.WRITE)
	keep.store_string("keep")
	keep.close()
	DirAccess.make_dir_recursive_absolute(mods.path_join("RaW"))
	if not LinkMaker.make(mods.path_join("RaW/link"), outside):
		print("SKIP test_replace_never_follows_a_link_out_of_the_old_copy: this platform cannot make a directory link")
		return
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml")])
	check(UpdateData.flag(ZipModImport.install(ZipModCheck.check(zip), zip, mods, ZipModImport.REPLACE)["ok"]), "replaced")
	check(FileAccess.file_exists(outside.path_join("keep.txt")), "the folder the link pointed at is untouched")


func test_a_damaged_entry_writes_nothing() -> void:
	var mods: String = _dir("damaged").path_join("Mods")
	DirAccess.make_dir_recursive_absolute(mods.path_join("Other"))
	var zip: String = _zip("RaW.zip", [_file("Data/a.xml", "abc"), _file("Data/a.xml/b.txt")])
	var plan: Dictionary = ZipModCheck.check(zip)
	check(UpdateData.flag(plan["ok"]), "the directory itself looks fine")
	var done: Dictionary = ZipModImport.install(plan, zip, mods, "")
	check(not UpdateData.flag(done["ok"]), "a file that is also a folder fails")
	check_equal(Array(DirAccess.get_directories_at(mods)), ["Other"], "the staging folder is removed and no mod folder exists")


func test_leftover_staging_folders_are_cleaned_but_other_hidden_folders_stay() -> void:
	var mods: String = _dir("leftover").path_join("Mods")
	DirAccess.make_dir_recursive_absolute(mods.path_join(ZipModImport.STAGING + "123/Data"))
	DirAccess.make_dir_recursive_absolute(mods.path_join(".other"))

	var zip: String = _zip("RaW.zip", [_file("Data/a.xml")])
	ZipModImport.stale_seconds = -1.0
	check(UpdateData.flag(ZipModImport.install(ZipModCheck.check(zip), zip, mods, "")["ok"]), "installed")
	ZipModImport.stale_seconds = 86400.0
	var found: Array = Array(DirAccess.get_directories_at(mods))
	found.sort()
	check_equal(found, [".other", "RaW"], "our old staging folder is removed, a foreign one stays")

extends DiffTestCase
## game#10301 "Edit as patch": the prompts, what is asked of the service, the load order and what gets opened.


func _entry(path: String, row: String = "mods:A1") -> Dictionary:
	return {"path": path, "copy_id": path + "|" + row, "size": 5}


func _confirm(title: String) -> void:
	check(actions.patch.question.visible, "asked: " + title)
	check_equal(actions.patch.question.title, title, "question")
	actions.patch.question.confirmed.emit()
	actions.patch.question.hide()
	pump()


func test_warns_once_copies_adds_the_mod_strongest_and_opens_the_file() -> void:
	open_actions()
	actions.edit_as_patch([_entry("data/x.lua")])
	pump()
	check_equal(service.patched.size(), 1, "only the dry run before the warning")
	check_equal(service.patched[0].get("dry_run"), true, "dry run")
	_confirm("Edit as patch")
	check_equal(service.patched.size(), 2, "then the copy")
	check_equal(layer_keys(), PackedStringArray(["mods:Test patch", "mods:A1", "mods:B1"]), "added as the strongest layer")
	check_equal(opened.size(), 1, "one file opens")
	check_contains(opened[0], "Data/x.lua", "the copy, not the original")
	check_contains(messages[0], "Opened in the system's default program.", "said")
	actions.edit_as_patch([_entry("data/y.lua")])
	pump()
	check(not actions.patch.question.visible, "warned only once")
	check_equal(layer_keys().size(), 3, "the patch mod is not added twice")
	close_actions()


func test_asks_before_many_or_large_files_and_opens_the_folder() -> void:
	open_actions()
	model.names.set_setting(PatchFlow.WARNED, true)
	service.patch_files = 21
	var entries: Array = []
	for index: int in 21:
		entries.append(_entry("data/%d.lua" % index))
	entries.append(_entry("data/0.lua", "mods:B1"))
	actions.edit_as_patch(entries)
	pump()
	var ids: Array = service.patched[0]["copy_ids"]
	check_equal(ids.size(), 21, "one copy per path")
	check_contains(actions.patch.question.dialog_text, "21 files", "count and size")
	_confirm("Copy this many files?")
	check_equal(opened, PackedStringArray([service.folder]), "the folder instead of 21 files")
	opened.clear()
	service.patch_files = 1
	service.patch_bytes = 50000001
	actions.edit_as_patch([_entry("data/big.dat")])
	pump()
	check_contains(actions.patch.question.dialog_text, "50.0 MB", "size")
	_confirm("Copy this many files?")
	check_contains(messages[messages.size() - 1], "your own .dat tool", ".dat is copied as it is")
	close_actions()


func test_cancel_copies_nothing() -> void:
	open_actions()
	actions.edit_as_patch([_entry("data/x.lua")])
	pump()
	actions.patch.question.canceled.emit()
	pump()
	check_equal(service.patched.size(), 1, "dry run only")
	check_equal(model.names.setting(PatchFlow.WARNED), null, "the warning comes again")
	close_actions()


func test_opens_in_the_chosen_program() -> void:
	open_actions()
	model.names.set_setting(PatchFlow.WARNED, true)
	model.names.set_setting(ExternalOpen.SETTING, "<fixture>/editor.exe")
	actions.edit_as_patch([_entry("data/x.lua")])
	pump()
	check_equal(started.size(), 1, "started")
	check_equal(started[0][0], "<fixture>/editor.exe", "the chosen program")
	check(opened.is_empty(), "not the system default")
	check_contains(messages[0], "Opened in your program.", "said")
	close_actions()


func test_refusals_say_why_and_change_nothing() -> void:
	open_actions()
	service.patch_error = "EAWR-MODS-SVC-0017"
	actions.edit_as_patch([_entry("data/x.lua")])
	pump()
	check_contains(messages[0], "cannot be written", "write-protected game folder")
	dirty = true
	actions.edit_as_patch([_entry("data/x.lua")])
	check_contains(messages[1], "Save or revert", "unsaved order")
	check_equal(layer_keys().size(), 2, "order untouched")
	close_actions()

extends TestCase
## Only a version that has come up is fallen back to, and one that never did is handed over to at most twice, on every
## hand-over path. A folder that cannot be written offers no channel choice.

const STABLE: String = "0.3.14.2"
const PREVIEW: String = "0.3.15-preview.1"

var _clients: Array[UpdateClient] = []


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for client: UpdateClient in _clients:
			if is_instance_valid(client):
				client.free()


func _install(store: UpdateStore, version: String) -> void:
	DirAccess.make_dir_recursive_absolute(store.version_dir(version))
	var file: FileAccess = FileAccess.open(store.version_dir(version).path_join("EAWR.exe"), FileAccess.WRITE)
	file.store_string("program " + version)
	file.close()
	store.mark_verified(version, "m")


## `count` starts of a portable folder of release 0.3.14; the versions they hand over to.
func _starts(store: UpdateStore, count: int, channel: String) -> Array[String]:
	var seen: Array[String] = []
	for start: int in count:
		store.cleanup()
		seen.append(str(UpdateHandover.target(store, "0.3.14", channel).get("version", "")))
	return seen


func test_a_stable_that_never_came_up_is_not_fallen_back_to() -> void:
	var store: UpdateStore = UpdateStore.new(UpdateFixture.temp_dir("never-up").path_join("updates"))
	_install(store, STABLE)
	store.activate(STABLE, "b")
	check_equal(_starts(store, 4, "stable"), [STABLE, STABLE, "", ""] as Array[String], "given up after two tries")
	_install(store, PREVIEW)
	store.activate(PREVIEW, "b")
	store.confirm(PREVIEW)
	check_equal(_starts(store, 6, "stable"), ["", "", "", "", "", ""] as Array[String], "Stable does not bring it back")
	check_equal(_starts(store, 1, "preview"), [PREVIEW] as Array[String], "the preview that works still runs")


func test_a_downloaded_stable_waits_for_install() -> void:
	var store: UpdateStore = UpdateStore.new(UpdateFixture.temp_dir("download-only").path_join("updates"))
	_install(store, STABLE)
	check_equal(_starts(store, 3, "stable"), ["", "", ""] as Array[String], "a download alone starts nothing")
	_install(store, PREVIEW)
	store.activate(PREVIEW, "b")
	check_equal(_starts(store, 3, "stable"), ["", "", ""] as Array[String], "nor under a preview that has not come up")
	check_equal(_starts(store, 3, "preview"), [PREVIEW, PREVIEW, ""] as Array[String], "which itself is tried twice")


## The previous pointer is a hand-over path too.
func test_a_previous_version_that_never_came_up_is_tried_twice() -> void:
	var store: UpdateStore = UpdateStore.new(UpdateFixture.temp_dir("previous-never-up").path_join("updates"))
	_install(store, STABLE)
	_install(store, "0.3.15")
	store.activate(STABLE, "b")
	store.activate("0.3.15", "b")
	var file: FileAccess = FileAccess.open(store.root.path_join("current.json"), FileAccess.WRITE)
	file.store_string("{ torn")
	file.close()
	check_equal(_starts(store, 3, "stable"), [STABLE, STABLE, ""] as Array[String], "two tries")


func test_a_fresh_extraction_starts_unconfirmed() -> void:
	var store: UpdateStore = UpdateStore.new(UpdateFixture.temp_dir("fresh-extraction").path_join("updates"))
	_install(store, STABLE)
	store.confirm(STABLE)
	_install(store, STABLE + ".new")
	check_equal(UpdateStageRunner.put_in_place(store, STABLE, "m"), "", "extracted again")
	check(not store.is_confirmed(STABLE), "the new files have not come up yet")


## The healed folder's stub publishes its restart at most twice for a version that never comes up.
func test_the_stub_hands_over_to_an_unconfirmed_version_twice() -> void:
	var base: String = UpdateFixture.temp_dir("stub-tries")
	var store: UpdateStore = UpdateStore.new(base.path_join("EAWR Mods/updates"))
	_install(store, "0.3.15")
	store.activate("0.3.15", "b")
	var script: GDScript = load("res://handover/handover_stub.gd")
	var stub: Node = script.new()
	stub.set("updates_root", store.root)
	stub.set("player_root", base.path_join("original"))
	stub.set("helper_source", "res://src/updater/apply_update_helper.gd")
	var action: String = base.path_join("userdata/launcher/next-action.json")
	DirAccess.make_dir_recursive_absolute(action.get_base_dir())
	var arguments: Dictionary = {"--eawr-launch-loop": action}
	var published: Array[bool] = []
	for start: int in 4:
		published.append(UpdateData.flag(stub.call("_hand_over", "0.3.15", arguments)))
	check_equal(published, [true, true, false, false] as Array[bool], "two hand-overs, then the folder's own launcher")
	store.confirm("0.3.15")
	check(UpdateData.flag(stub.call("_hand_over", "0.3.15", arguments)), "once it has come up there is no limit")
	stub.free()


## What the healed folder's own 0.2.6 launcher does to the shared state.json when the stub has opened it: it counts the
## version on probation in "handoff_tries" as a number (anything else reads as 0, and is overwritten) and starts it at
## most twice. True when it would start it.
func _old_launcher_starts(store: UpdateStore, version: String) -> bool:
	var state: Dictionary = store.read_state()
	if str(state.get("pending_confirm", "")) != version:
		return true
	var tries: int = UpdateData.integer(state.get("handoff_tries", 0)) + 1
	state["handoff_tries"] = tries
	store.write_state(state)
	return tries <= 2


## In a healed folder a version that never comes up gets two starts, then the stub and the old launcher both stay.
func test_the_stub_and_an_old_launcher_give_up_together() -> void:
	var base: String = UpdateFixture.temp_dir("stub-and-old")
	var store: UpdateStore = UpdateStore.new(base.path_join("EAWR Mods/updates"))
	_install(store, "0.3.15")
	store.activate("0.3.15", "b")
	var script: GDScript = load("res://handover/handover_stub.gd")
	var stub: Node = script.new()
	stub.set("updates_root", store.root)
	stub.set("player_root", base.path_join("original"))
	stub.set("helper_source", "res://src/updater/apply_update_helper.gd")
	var action: String = base.path_join("userdata/launcher/next-action.json")
	DirAccess.make_dir_recursive_absolute(action.get_base_dir())
	var arguments: Dictionary = {"--eawr-launch-loop": action}
	var started: Array[String] = []
	for start: int in 6:
		if UpdateData.flag(stub.call("_hand_over", "0.3.15", arguments)):
			started.append("stub")
		else:
			started.append("old" if _old_launcher_starts(store, "0.3.15") else "")
	check_equal(started, ["stub", "stub", "", "", "", ""] as Array[String], "two starts, then both stay")
	_install(store, "0.3.16")
	store.activate("0.3.16", "b")
	check(UpdateData.flag(stub.call("_hand_over", "0.3.16", arguments)), "Install of a later version starts the count again")
	stub.free()


func test_a_folder_that_cannot_be_written_offers_no_channel_choice() -> void:
	var work: String = UpdateFixture.temp_dir("channel-read-only")
	var file: FileAccess = FileAccess.open(work.path_join("not-a-folder"), FileAccess.WRITE)
	file.store_string("x")
	file.close()
	var client: UpdateClient = UpdateHome.client(work.path_join("not-a-folder/kit"), "Windows", "")
	var panel: UpdatesPanel = UpdatesPanel.new(client)
	panel.startup_checks_allowed = false
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(panel)
	panel.set_installed("0.3.15", work.path_join("not-a-folder/kit"))
	var channel: OptionButton = panel.get("_channel")
	check(channel.disabled, "the choice cannot be saved, so it cannot be made")
	check_equal(channel.tooltip_text, UpdateHome.BLOCKED_NOTE, "the list says why")
	var status: Label = panel.get("_status")
	check_equal(status.text, UpdateHome.BLOCKED_NOTE, "and so does the line under it")
	panel.free()  # frees the client with it


## "Try again" on the service bar says hello a second time. The start-of-session cleanup must not run again: it would
## delete an update that is still unpacking.
func test_a_second_hello_leaves_an_unpacking_update_alone() -> void:
	var root: String = UpdateFixture.temp_dir("second-hello").path_join("updates")
	var store: UpdateStore = UpdateStore.new(root)
	_install(store, "0.3.15")
	store.activate("0.3.15", "b")
	store.confirm("0.3.15")
	var player_root: String = store.version_dir("0.3.15")
	var client: UpdateClient = UpdateHome.client(player_root, "Windows", "")
	var panel: UpdatesPanel = UpdatesPanel.new(client)
	panel.startup_checks_allowed = false
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(panel)
	panel.set_installed("0.3.15", player_root)
	var unpacking: String = store.version_dir("0.3.16") + ".new"
	DirAccess.make_dir_recursive_absolute(unpacking)
	panel.set_installed("0.3.15", player_root)
	check(DirAccess.dir_exists_absolute(unpacking), "the unpacking folder survives")
	panel.free()

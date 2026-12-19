extends TestCase
## Launcher issue 231: "Start EAWR from Steam" swaps the Forces of Corruption start file and puts it back. All files
## are made up.

const STOCK: String = "the file Steam installed"
const UPDATED: String = "a newer file from a game update"
const OURS: String = "EAWR-STEAM-STANDIN-1 first"
const OURS_NEWER: String = "EAWR-STEAM-STANDIN-1 second"

var _root: String = ""


func test_on_keeps_the_original_and_off_puts_it_back() -> void:
	var steam: SteamStart = _setup("roundtrip")
	check_equal(steam.state(), SteamStart.State.OFF, "stock install")
	check_equal(steam.turn_on(), "", "turn on")
	check_equal(steam.state(), SteamStart.State.ON, "on")
	check_equal(_read("game/runme2.exe"), OURS, "stand-in in place")
	check_equal(_read("game/runme2.eawr-original.exe"), STOCK, "original kept")
	var json: Variant = JSON.parse_string(_read("game/runme2.eawr.json"))
	var settings: Dictionary = {}
	if json is Dictionary:
		settings = json
	check(str(settings.get("eawr", "")).ends_with("EAWR.exe"), "settings name EAWR.exe")
	check(_read("game/Restore Steam launch (EAWR).cmd").contains("runme2.eawr-original.exe"), "restore script")
	check_equal(steam.turn_on(), "", "turning on twice")
	check_equal(_read("game/runme2.eawr-original.exe"), STOCK, "the stand-in never replaces the kept original")
	check_equal(steam.turn_off(), "", "turn off")
	check_equal(steam.state(), SteamStart.State.OFF, "off")
	check_equal(_read("game/runme2.exe"), STOCK, "original back")
	_check_no_own_files()


func test_steam_putting_its_file_back_is_seen_and_never_overwritten() -> void:
	var steam: SteamStart = _setup("undone")
	steam.turn_on()
	_write("game/runme2.exe", UPDATED)
	check_equal(steam.state(), SteamStart.State.UNDONE, "an update replaced the stand-in")
	check_equal(steam.turn_off(), "", "leave it off")
	check_equal(_read("game/runme2.exe"), UPDATED, "Steam's newer file stays")
	_check_no_own_files()
	steam.turn_on()
	_write("game/runme2.exe", UPDATED)
	check_equal(steam.turn_on(), "", "set up again")
	check_equal(_read("game/runme2.eawr-original.exe"), UPDATED, "the newer file is the original now")
	check_equal(_read("game/runme2.exe"), OURS, "stand-in in place")


func test_refresh_follows_a_newer_stand_in() -> void:
	var steam: SteamStart = _setup("newer")
	steam.turn_on()
	_write("kit/eawr_steam_start.exe", OURS_NEWER)
	check_equal(steam.state(), SteamStart.State.ON, "the installed stand-in is still ours")
	check_equal(steam.refresh(), "", "refresh")
	check_equal(_read("game/runme2.exe"), OURS_NEWER, "newer stand-in")
	check_equal(_read("game/runme2.eawr-original.exe"), STOCK, "original unchanged")


func test_nothing_is_offered_without_the_stand_in_or_the_steam_library() -> void:
	var steam: SteamStart = _setup("unavailable")
	DirAccess.remove_absolute(_root.path_join("kit/eawr_steam_start.exe"))
	check_equal(steam.state(), SteamStart.State.UNAVAILABLE, "kit without the stand-in")
	check(not steam.turn_on().is_empty(), "turning on refuses")
	check_equal(_read("game/runme2.exe"), STOCK, "untouched")
	steam = _setup("not_steam")
	DirAccess.remove_absolute(_root.path_join("game/corruption/steam_api64.dll"))
	check_equal(steam.state(), SteamStart.State.UNAVAILABLE, "not a Steam install")


func test_a_lost_original_is_reported() -> void:
	var steam: SteamStart = _setup("lost")
	steam.turn_on()
	DirAccess.remove_absolute(_root.path_join("game/runme2.eawr-original.exe"))
	check_equal(steam.state(), SteamStart.State.NO_ORIGINAL, "state")
	check_contains(steam.turn_off(), "Verify integrity", "says how to get it back")
	check_equal(_read("game/runme2.exe"), OURS, "the only start file stays")


func test_a_failed_swap_never_costs_the_start_file_or_the_original() -> void:
	# Another program holding the staged copy makes its rename fail, as a virus scanner can.
	var steam: SteamStart = _setup("held_copy")
	var held: FileAccess = _hold("game/runme2.exe.eawr-new")
	check(not steam.turn_on().is_empty(), "turning on reports the failure")
	held.close()
	check_equal(_read("game/runme2.exe"), STOCK, "Steam's start file stays")
	check_equal(steam.state(), SteamStart.State.OFF, "still off")
	check_equal(steam.turn_on(), "", "works once the file is free")
	held = _hold("game/runme2.exe.eawr-new")
	check(not steam.turn_off().is_empty(), "turning off reports the failure")
	held.close()
	check_equal(_read("game/runme2.exe"), OURS, "the stand-in stays")
	check_equal(_read("game/runme2.eawr-original.exe"), STOCK, "the original stays kept")
	check_equal(steam.turn_off(), "", "turn off")
	check_equal(_read("game/runme2.exe"), STOCK, "original back")


func test_a_refresh_that_cannot_replace_the_running_stand_in_keeps_the_original() -> void:
	var steam: SteamStart = _setup("running")
	check_equal(steam.turn_on(), "", "turn on")
	_write("kit/eawr_steam_start.exe", OURS_NEWER)
	var held: FileAccess = FileAccess.open(_root.path_join("game/runme2.exe"), FileAccess.READ)
	check(not steam.refresh().is_empty(), "the refresh reports the failure")
	held.close()
	check_equal(steam.state(), SteamStart.State.ON, "the old stand-in is still ours")
	check_equal(steam.turn_on(), "", "set up again")
	check_equal(_read("game/runme2.eawr-original.exe"), STOCK, "the stand-in never becomes the original")
	check_equal(steam.turn_off(), "", "turn off")
	check_equal(_read("game/runme2.exe"), STOCK, "original back")


func test_a_damaged_settings_file_and_another_stand_in_keep_the_original() -> void:
	for choice: String in ["leave", "redo"]:
		var steam: SteamStart = _setup("damaged_" + choice)
		steam.turn_on()
		_write("game/runme2.eawr.json", "{")
		_write("kit/eawr_steam_start.exe", OURS_NEWER)
		check_equal(steam.state(), SteamStart.State.ON, "the stand-in is known by its content")
		if choice == "leave":
			check_equal(steam.turn_off(), "", "leave it off")
			check_equal(_read("game/runme2.exe"), STOCK, "original back")
		else:
			check_equal(steam.turn_on(), "", "set up again")
			check_equal(_read("game/runme2.eawr-original.exe"), STOCK, "original kept")
			check_equal(_read("game/runme2.exe"), OURS_NEWER, "newer stand-in")


func test_a_stand_in_is_never_taken_for_the_original() -> void:
	var steam: SteamStart = _setup("kept_stand_in")
	_write("game/runme2.exe", OURS)
	_write("game/runme2.eawr-original.exe", OURS_NEWER)
	check_equal(steam.state(), SteamStart.State.NO_ORIGINAL, "a kept stand-in is not an original")
	check_contains(steam.turn_off(), "Verify integrity", "says how to get it back")
	check_equal(_read("game/runme2.exe"), OURS, "the only start file stays")
	_write("game/runme2.exe", STOCK)
	check_equal(steam.state(), SteamStart.State.OFF, "after Verify integrity")
	check_equal(steam.turn_on(), "", "turn on")
	check_equal(_read("game/runme2.eawr-original.exe"), STOCK, "the real original is kept")


func test_a_kit_program_without_the_mark_is_not_installed() -> void:
	var steam: SteamStart = _setup("unmarked_kit")
	_write("kit/eawr_steam_start.exe", "a program that could not be recognised again")
	check_equal(steam.state(), SteamStart.State.UNAVAILABLE, "not offered")
	check(not steam.turn_on().is_empty(), "turning on refuses")
	check_equal(_read("game/runme2.exe"), STOCK, "untouched")


func test_a_swap_cut_off_between_its_renames_is_repaired() -> void:
	var steam: SteamStart = _setup("cut_off")
	steam.turn_on()
	DirAccess.remove_absolute(_root.path_join("game/runme2.exe"))
	check_equal(steam.refresh(), "", "refresh")
	check_equal(_read("game/runme2.exe"), STOCK, "Steam has a start file again")
	check_equal(_read("game/runme2.eawr-original.exe"), STOCK, "the original stays kept")
	_write("game/runme2.exe.eawr-old", UPDATED)
	DirAccess.remove_absolute(_root.path_join("game/runme2.exe"))
	DirAccess.remove_absolute(_root.path_join("game/runme2.eawr-original.exe"))
	steam.refresh()
	check_equal(_read("game/runme2.exe"), UPDATED, "the file moved aside goes back")


func _setup(name: String) -> SteamStart:
	_root = "user://steam_start/%s" % name
	for folder: String in ["game/corruption", "kit"]:
		DirAccess.make_dir_recursive_absolute(_root.path_join(folder))
	for file_name: String in DirAccess.get_files_at(_root.path_join("game")):
		DirAccess.remove_absolute(_root.path_join("game").path_join(file_name))
	_write("game/runme2.exe", STOCK)
	_write("game/corruption/steam_api64.dll", "made up")
	_write("kit/EAWR.exe", "made up")
	_write("kit/eawr_steam_start.exe", OURS)
	return SteamStart.new(_root.path_join("game"), _root.path_join("kit"))


func _check_no_own_files() -> void:
	for file_name: String in ["runme2.eawr-original.exe", "runme2.eawr.json", "Restore Steam launch (EAWR).cmd",
			"runme2.exe.eawr-new", "runme2.exe.eawr-old", "runme2.eawr-original.exe.eawr-old"]:
		check(not FileAccess.file_exists(_root.path_join("game").path_join(file_name)), file_name + " left behind")


func _write(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(_root.path_join(path), FileAccess.WRITE)
	file.store_string(text)
	file.close()


## Holds the file open the way another program can: it may still be written, but not renamed or deleted (Windows).
func _hold(path: String) -> FileAccess:
	_write(path, "held")
	return FileAccess.open(_root.path_join(path), FileAccess.READ)


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(_root.path_join(path))

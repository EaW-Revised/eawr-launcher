extends TestCase
## The restore script of "Start EAWR from Steam", run by cmd.exe over made-up files. Windows only.

const STOCK: String = "the file Steam installed"
const UPDATED: String = "a newer file from a game update"
const OURS: String = "EAWR-STEAM-STANDIN-1 first"
const KEPT: String = "runme2.eawr-original.exe"

var _game: String = ""


func test_it_puts_the_original_back_without_a_search_path() -> void:
	if OS.get_name() != "Windows":
		return
	_setup("no_path", OURS)
	check_equal(_run({"PATH": "nothing"}), 0, "exit code")
	check_equal(_read("runme2.exe"), STOCK, "original back")
	check(not FileAccess.file_exists(_game.path_join(KEPT)), "kept copy gone")


func test_it_deletes_nothing_when_the_file_search_cannot_run() -> void:
	if OS.get_name() != "Windows":
		return
	_setup("no_search", OURS)
	check_equal(_run({"PATH": "nothing", "SystemRoot": "nothing"}), 1, "exit code")
	check_equal(_read("runme2.exe"), OURS, "nothing changed")
	check_equal(_read(KEPT), STOCK, "the kept original stays")


func test_it_keeps_a_file_steam_put_back() -> void:
	if OS.get_name() != "Windows":
		return
	_setup("updated", UPDATED)
	check_equal(_run({}), 0, "exit code")
	check_equal(_read("runme2.exe"), UPDATED, "Steam's file stays")
	check(not FileAccess.file_exists(_game.path_join(KEPT)), "kept copy gone")


func test_it_never_puts_a_stand_in_back_as_the_original() -> void:
	if OS.get_name() != "Windows":
		return
	_setup("kept_stand_in", OURS)
	_write(KEPT, OURS)
	check_equal(_run({}), 1, "exit code")
	check_equal(_read(KEPT), OURS, "nothing deleted")


func test_it_works_in_a_folder_with_cyrillic_and_cjk_letters() -> void:
	if OS.get_name() != "Windows":
		return
	_setup("w %s %s" % [String.chr(0x43A) + String.chr(0x430), String.chr(0x6F22) + String.chr(0x5B57)], OURS)
	check_equal(_run({}), 0, "exit code")
	check_equal(_read("runme2.exe"), STOCK, "original back")
	check(not FileAccess.file_exists(_game.path_join(KEPT)), "kept copy gone")


func _setup(name: String, entry: String) -> void:
	_game = "user://steam_restore/%s" % name
	DirAccess.make_dir_recursive_absolute(_game)
	for file_name: String in DirAccess.get_files_at(_game):
		DirAccess.remove_absolute(_game.path_join(file_name))
	_write("runme2.exe", entry)
	_write(KEPT, STOCK)
	_write("Restore Steam launch (EAWR).cmd", SteamStart.RESTORE_SCRIPT.replace("\n", "\r\n"))
	_write("run.cmd", "@echo off\r\ncall \"%~dp0Restore Steam launch (EAWR).cmd\" <nul\r\nexit /b %errorlevel%\r\n")


## Runs the script with these variables changed for it, and returns its exit code.
func _run(variables: Dictionary) -> int:
	var shell: String = OS.get_environment("ComSpec")
	var before: Dictionary = {}
	for key: String in variables:
		before[key] = OS.get_environment(key)
		OS.set_environment(key, str(variables[key]))
	var output: Array = []
	var script: String = ProjectSettings.globalize_path(_game.path_join("run.cmd")).replace("/", "\\")
	var code: int = OS.execute(shell, ["/d", "/c", script], output, true)
	for key: String in before:
		OS.set_environment(key, str(before[key]))
	return code


func _write(file_name: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(_game.path_join(file_name), FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _read(file_name: String) -> String:
	return FileAccess.get_file_as_string(_game.path_join(file_name))

extends TestCase
## SteamCMD in its own window: the command, the list of downloads, the results from its log, and a run with a fake SteamCMD
## that asks for the password itself. The password must reach the fake and nothing the launcher writes.

const PASSWORD: String = "Pr0be-Secret-77"
const GUARD: String = "QX7Z9"
const ACCOUNT: String = "probe_player"
## Asks like SteamCMD, keeps a saved login, and answers by item number.
const FAKE: String = """#!/bin/sh
here=$(dirname "$0"); mkdir -p "$here/logs" "$HOME/Steam/config"; log="$here/logs/console_log.txt"
say() { echo "$1"; echo "[2026-01-02 03:04:05] $1" >> "$log"; }
printf '%s\\n' "$@" > "$here/seen-arguments"
list=""; folder=""; name=""
while [ $# -gt 0 ]; do
  case "$1" in +runscript) list="$2";; +force_install_dir) folder="$2";; +login) name="$2";; esac; shift
done
saved="$HOME/Steam/config/config.vdf"
if [ -f "$saved" ]; then say "Logging in using cached credentials."
else
  say "Cached credentials not found."; printf 'password: '; read -r password; printf 'Steam Guard code:'; read -r code
  say "Logging in user '$name' to Steam Public..."
  if [ "$password" != "Pr0be-Secret-77" ]; then say "FAILED (Invalid Password)"; exit 5; fi
  if [ "$code" != "QX7Z9" ]; then say "FAILED (Two-factor code mismatch)"; exit 5; fi
  echo token > "$saved"
fi
while read -r word app id; do
  case "$word $id" in
    "workshop_download_item 22") say "ERROR! Download item 22 failed (Missing decryption key).";;
    "workshop_download_item 99") sleep 60;;
    "workshop_download_item "*) mkdir -p "$folder/steamapps/workshop/content/32470/$id"; say "Success. Downloaded item $id to \\"$folder\\" (12 bytes) ";;
    "app_update "*) say "Success! App '32470' fully installed.";;
  esac
done < "$list"
"""

var _answers: String = PASSWORD + "\n" + GUARD + "\n"


func _log(text: String) -> SteamCmdLog:
	return SteamCmdLog.read(text)


func test_results_in_the_log() -> void:
	var log: SteamCmdLog = _log("""[2026-12-13 18:24:49] Success. Downloaded item 2046607781 to "<files>/a b" (1234 bytes)
[2026-12-13 18:24:49] ERROR! Download item 7 failed (Missing decryption key).
[2026-12-13 18:24:49] ERROR! Download item 8 failed (Failure).\r
[2026-12-13 18:24:49] Success! App '740' fully installed.
[2026-12-13 18:24:49] ERROR! Failed to install app '32470' (No subscription)
""")
	check_equal(log.items, {"2046607781": SteamCmdLog.Reason.NONE, "7": SteamCmdLog.Reason.OWNERS_ONLY, "8": SteamCmdLog.Reason.FAILED} as Dictionary[String, SteamCmdLog.Reason], "mods")
	check(log.game_known and log.game == SteamCmdLog.Reason.NOT_OWNED, "the game, not another app")
	check_equal(log.login, SteamCmdLog.Reason.NONE, "the login worked")
	check(_log("Success! App '32470' fully installed.").game_known, "the game arrived")


func test_login_problems_in_the_log() -> void:
	check_equal(_log("[2026-12-13 18:25:27] ERROR (No Connection)\n").login, SteamCmdLog.Reason.OFFLINE, "offline")
	check_equal(_log("Logging in user 'x' [U:1:0] to Steam Public...FAILED (Rate Limit Exceeded)\n").login, SteamCmdLog.Reason.WAIT, "on the same line")
	check_equal(_log("ERROR (Invalid Password)\n").login, SteamCmdLog.Reason.LOGIN, "wrong password")
	for reason: SteamCmdLog.Reason in SteamCmdLog.Reason.values():
		check(reason == SteamCmdLog.Reason.NONE or not str(SteamCmdLog.WORDS.get(reason, "")).is_empty(), "words for reason %d" % reason)


func test_command_and_list() -> void:
	var arguments: PackedStringArray = SteamCmdRun.arguments(ACCOUNT, "/data/EaW files", "/data/run/downloads.txt")
	check(arguments.find("+force_install_dir") < arguments.find("+login"), "SteamCMD wants the folder before the login")
	check_equal(arguments[arguments.find("+login") + 2], "+runscript", "only the name follows the login")
	check_equal(SteamCmdRun.list_text(true, PackedStringArray(["11", "22"])),
		"@ShutdownOnFailedCommand 0\napp_update 32470 validate\nworkshop_download_item 32470 11\nworkshop_download_item 32470 22\n", "the list")
	for name: String in ["", "+quit", "a b", "-x", "a;b", "a\nb"]:
		check(not SteamCmdRun.account_ok(name), "not an account name: " + name.c_escape())
	check(SteamCmdRun.account_ok("old.name@example.com"), "an old account named by its mail address")


func test_steam_folders_are_refused() -> void:
	check(not SteamCmdRun.folder_problem("/games/steamapps/common/Star Wars").is_empty(), "inside a Steam library")
	check(not SteamCmdRun.folder_problem("files").is_empty(), "not a full path")
	check_equal(SteamCmdRun.folder_problem(ProjectSettings.globalize_path("user://EAWR Steam files")), "", "a folder of its own")


func test_shell_quoting_and_process_family() -> void:
	if HostPlatform.posix():
		var path: String = ProjectSettings.globalize_path("user://quoted")
		SteamCmdProcess.run_hidden("/bin/sh", PackedStringArray(["-c", "printf %s " + SteamCmdProcess.quoted("it's $HOME `x` \"q\"") + " > " + SteamCmdProcess.quoted(path)]))
		check_equal(FileAccess.get_file_as_string(path), "it's $HOME `x` \"q\"", "nothing is expanded")
	check_equal(SteamCmdProcess.family(10, "  10   1\n 11  10\n 12 11\n 13 1\n"), PackedInt32Array([10, 11, 12]), "parents first, strangers not")


func test_windows_signature_answer() -> void:
	check(SteamCmdProcess.windows_signature_ok("Valid\r\nCN=Valve, OU=Digital ID Class 3, O=Valve, S=Washington, C=US\r\n"), "Valve")
	check(SteamCmdProcess.windows_signature_ok("Valid\r\nCN=Valve Corp., O=Valve Corp., L=Bellevue, C=US\r\n"), "Valve Corp.")
	check(not SteamCmdProcess.windows_signature_ok("Valid\r\nCN=Valve, O=Valve Fans Ltd, C=US\r\n"), "another company")
	check(not SteamCmdProcess.windows_signature_ok("HashMismatch\r\nCN=Valve, O=Valve, C=US\r\n"), "a changed file")
	check(not SteamCmdProcess.windows_signature_ok("NotSigned\r\n\r\n"), "no signature")


func _prepare() -> SteamCmdRun:
	SteamCmdPlaces.delete_all()
	DirAccess.make_dir_recursive_absolute(SteamCmdPlaces.program_dir())
	var file: FileAccess = FileAccess.open(SteamCmdPlaces.program(), FileAccess.WRITE)
	file.store_string(FAKE)
	file.close()
	FileAccess.set_unix_permissions(SteamCmdPlaces.program(), 0x1C0)
	return _run()


func _run() -> SteamCmdRun:
	var run: SteamCmdRun = SteamCmdRun.new()
	run.process.open_script = func(script: String) -> bool: # the "window": what the player types arrives on its input
		return OS.create_process("/bin/sh", PackedStringArray(["-c", 'printf "%s" "$1" | /bin/sh "$2" >/dev/null 2>&1', "window", _answers, script])) > 0
	return run


## Runs to the end and returns [problem, result].
func _finish(run: SteamCmdRun, ids: PackedStringArray, game: bool = false, cancel: bool = false) -> Array:
	var ends: Array = []
	run.finished.connect(func(problem: String, result: SteamCmdLog) -> void: ends.append_array([problem, result]))
	check_equal(run.start(ACCOUNT, ProjectSettings.globalize_path("user://it's $HOME files"), game, ids), "", "started")
	var deadline: int = Time.get_ticks_msec() + 8000
	while ends.is_empty() and Time.get_ticks_msec() < deadline:
		OS.delay_msec(20)
		if cancel and run.done_count() == 1:
			run.cancel()
		run._process(1.0)
	run.free()
	return ends if check(ends.size() == 2, "the run ended") else ["no end", SteamCmdLog.new()]


func _files_with(text: String, folder: String) -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	for name: String in DirAccess.get_files_at(folder):
		if FileAccess.get_file_as_bytes(folder.path_join(name)).get_string_from_ascii().contains(text) and name != "steamcmd.sh":
			found.append(folder.path_join(name))
	for name: String in DirAccess.get_directories_at(folder):
		found.append_array(_files_with(text, folder.path_join(name)))
	return found


func test_run_with_login_then_with_the_saved_login() -> void:
	if not HostPlatform.posix():
		return
	var ends: Array = _finish(_prepare(), PackedStringArray(["11", "22", "33"]), true)
	var log: SteamCmdLog = ends[1]
	check_equal(ends[0], "", "the list was worked through")
	check_equal(log.items, {"11": SteamCmdLog.Reason.NONE, "22": SteamCmdLog.Reason.OWNERS_ONLY, "33": SteamCmdLog.Reason.NONE} as Dictionary[String, SteamCmdLog.Reason], "one refused mod does not stop the next")
	check(log.game_known and log.game == SteamCmdLog.Reason.NONE, "the game")
	check(DirAccess.dir_exists_absolute(SteamCmdPlaces.item_dir(ProjectSettings.globalize_path("user://it's $HOME files"), "33")), "in the chosen folder")
	for secret: String in [PASSWORD, GUARD]:
		check_equal(_files_with(secret, OS.get_user_data_dir()), PackedStringArray(), "a secret in a file or in the command")
	check_equal(Array(_files_with(ACCOUNT, OS.get_user_data_dir())).map(func(path: String) -> String: return path.get_file()), ["seen-arguments"], "the name stays only in the fake's own note")
	check(not DirAccess.dir_exists_absolute(SteamCmdPlaces.run_dir()), "list and script are gone")
	_answers = ""
	check_equal(_finish(_run(), PackedStringArray(["11"]))[0], "", "the second run needs no password")
	check(SteamCmdPlaces.delete_all() and not DirAccess.dir_exists_absolute(SteamCmdPlaces.session_dir()), "the saved login can be deleted")
	UpdateStore.remove_tree("user://it's $HOME files")


func test_wrong_password_closed_window_and_cancel() -> void:
	if not HostPlatform.posix():
		return
	_answers = "wrong\n\n"
	check_contains(str(_finish(_prepare(), PackedStringArray(["11"]))[0]), "login did not work", "wrong password")
	_answers = PASSWORD + "\nwrong\n"
	check_contains(str(_finish(_prepare(), PackedStringArray(["11"]))[0]), "login did not work", "wrong Steam Guard code")
	_answers = PASSWORD + "\n" + GUARD + "\n"
	var started: int = Time.get_ticks_msec()
	var ends: Array = _finish(_prepare(), PackedStringArray(["11", "99", "33"]), false, true)
	check_equal(ends[0], SteamCmdRun.CLOSED, "cancel during the second mod")
	var log: SteamCmdLog = ends[1]
	check_equal(log.items.size(), 1, "the first one is kept")
	check(Time.get_ticks_msec() - started < 7000, "the long download was ended")
	SteamCmdPlaces.delete_all()
	UpdateStore.remove_tree("user://it's $HOME files")

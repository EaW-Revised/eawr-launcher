extends TestCase
## SteamCMD: the download from Valve and its check, the conversation with the program, and the texts for its results.

const FAKE: String = """#!/bin/sh
echo "Loading Steam API...OK"
printf 'Steam>'
while read -r word app id; do
  case "$word" in
    workshop_download_item)
      case "$id" in
        11) echo "Downloading item 11 ..."; echo "Success. Downloaded item 11 to \\"$HOME/11\\" (12 bytes) ";;
        22) echo "ERROR! Download item 22 failed (Missing decryption key).";;
        *) sleep 60;;
      esac;;
    quit) echo "Unloading Steam API...OK"; exit 0;;
  esac
  printf 'Steam>'
done
"""


func _fed(text: String) -> Array[Dictionary]:
	return SteamCmdTalk.new().feed(text.to_utf8_buffer())


func test_results_of_items_and_the_game() -> void:
	check_equal(_fed("Success. Downloaded item 2046607781 to \"<files>/a b\" (1234 bytes) \n"),
		[{"kind": "item", "id": "2046607781", "reason": SteamCmdTalk.Reason.NONE}] as Array[Dictionary], "a mod")
	check_equal(_fed("ERROR! Download item 7 failed (Missing decryption key).\n")[0]["reason"], SteamCmdTalk.Reason.OWNERS_ONLY, "for owners only")
	check_equal(_fed("ERROR! Download item 7 failed (Failure).\n")[0]["reason"], SteamCmdTalk.Reason.FAILED, "any other failure")
	check_equal(_fed("Success! App '32470' fully installed.\n"), [{"kind": "game", "reason": SteamCmdTalk.Reason.NONE}] as Array[Dictionary], "the game")
	check_equal(_fed("ERROR! Failed to install app '32470' (No subscription)\n")[0]["reason"], SteamCmdTalk.Reason.NOT_OWNED, "game not owned")
	check_equal(_fed("Success! App '740' fully installed.\n").size(), 0, "another game is not ours")
	check_equal(_fed(" Update state (0x61) downloading, progress: 12.50 (125 / 1000)\n"),
		[{"kind": "progress", "step": "downloading", "fraction": 0.125}] as Array[Dictionary], "progress")


func test_text_in_pieces_and_colours() -> void:
	var talk: SteamCmdTalk = SteamCmdTalk.new()
	var results: Array[Dictionary] = []
	for byte: int in "\u001b[0mOK\r\n\u001b[1m\nSteam>\u001b[0mERROR! Download item 5 failed (No Connection).\r\nSteam>".to_utf8_buffer():
		results.append_array(talk.feed(PackedByteArray([byte])))
	results.append_array(talk.feed("\u001b[0m".to_utf8_buffer()))
	var kinds: Array = results.map(func(result: Dictionary) -> String: return str(result["kind"]))
	check_equal(kinds, ["ready", "item", "ready"], "each question once, however the text is cut")
	check_equal(results[1]["reason"], SteamCmdTalk.Reason.OFFLINE, "the result between them")


func test_every_reason_has_words() -> void:
	for reason: SteamCmdTalk.Reason in SteamCmdTalk.Reason.values():
		check(reason == SteamCmdTalk.Reason.NONE or not str(SteamCmdTalk.WORDS.get(reason, "")).is_empty(), "reason %d" % reason)


func test_windows_signature_answer() -> void:
	check(SteamCmdProcess.windows_signature_ok("Valid\r\nCN=Valve, OU=Digital ID Class 3, O=Valve, S=Washington, C=US\r\n"), "Valve")
	check(SteamCmdProcess.windows_signature_ok("Valid\r\nCN=Valve Corp., O=Valve Corp., L=Bellevue, C=US\r\n"), "Valve Corp.")
	check(not SteamCmdProcess.windows_signature_ok("Valid\r\nCN=Valve, O=Valve Fans Ltd, C=US\r\n"), "another company")
	check(not SteamCmdProcess.windows_signature_ok("HashMismatch\r\nCN=Valve, O=Valve, C=US\r\n"), "a changed file")
	check(not SteamCmdProcess.windows_signature_ok("NotSigned\r\n\r\n"), "no signature")


func test_conversation_with_a_real_process() -> void:
	if not HostPlatform.posix():
		return
	var folder: String = ProjectSettings.globalize_path("user://steamcmd-fake")
	UpdateStore.remove_tree(folder)
	DirAccess.make_dir_recursive_absolute(folder)
	var program: String = folder.path_join("steamcmd.sh")
	var file: FileAccess = FileAccess.open(program, FileAccess.WRITE)
	file.store_string(FAKE)
	file.close()
	FileAccess.set_unix_permissions(program, 0x1C0) # rwx for the owner
	var process: SteamCmdProcess = SteamCmdProcess.new()
	check(process.start(program, folder.path_join("home"), PackedStringArray()), "started")
	var talk: SteamCmdTalk = SteamCmdTalk.new()
	check_equal(_until_ready(process, talk).size(), 1, "ready for the first command")
	process.send("workshop_download_item 32470 11")
	check_equal(_until_ready(process, talk)[0], {"kind": "item", "id": "11", "reason": SteamCmdTalk.Reason.NONE}, "a mod arrived")
	process.send("workshop_download_item 32470 22")
	check_equal(_until_ready(process, talk)[0]["reason"], SteamCmdTalk.Reason.OWNERS_ONLY, "a refused mod")
	process.send("workshop_download_item 32470 33")
	check(process.is_running(), "a long download runs")
	process.stop()
	check(not process.is_running(), "cancel ends it")
	check(DirAccess.dir_exists_absolute(folder.path_join("home")), "SteamCMD had its own home folder")
	UpdateStore.remove_tree(folder)


func _until_ready(process: SteamCmdProcess, talk: SteamCmdTalk) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var deadline: int = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		results.append_array(talk.feed(process.read()))
		if not results.is_empty() and results[-1]["kind"] == "ready":
			return results
		OS.delay_msec(5)
	failures.append("no answer from the fake SteamCMD")
	return [{}, {}] as Array[Dictionary]

class_name LauncherArguments
extends RefCounted
## Parse argv tokens; preserve paths as one argument without shell quoting.


static func from_command_line() -> Dictionary:
	var all_arguments: PackedStringArray = OS.get_cmdline_args()
	all_arguments.append_array(OS.get_cmdline_user_args())
	return parse(all_arguments)


static func parse(tokens: PackedStringArray) -> Dictionary:
	var parsed: Dictionary = {}
	var index: int = 0
	while index < tokens.size():
		var key: String = tokens[index]
		var equals: int = key.find("=")
		if equals > 0 and _accepted(key.left(equals)):
			parsed[key.left(equals)] = key.substr(equals + 1)
		elif _accepted(key) and index + 1 < tokens.size() and not tokens[index + 1].begins_with("--"):
			parsed[key] = tokens[index + 1]
			index += 1
		index += 1
	return parsed


static func service_arguments(options: Dictionary) -> PackedStringArray:
	var user_data: String = str(options.get("--user-data", ""))
	return PackedStringArray(["--user-data", user_data]) if not user_data.is_empty() else PackedStringArray()


static func _accepted(key: String) -> bool:
	return key.begins_with("--eawr-") or key == "--quit-after-frames" or key == "--quit-after-seconds" or key == "--user-data"

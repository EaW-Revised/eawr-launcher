class_name ProfileArguments
extends RefCounted
## Only the native launcher's player_start_requested switches keep saved settings in effect.

# Keep in sync with player_switches in the game launcher (launch_plan.cpp).
const PLAYER_SWITCHES: Array[String] = [
	"--eawr-render-profile", "--eawr-depth-prepass", "--eawr-allow-unknown-build", "--eawr-engine-unverified",
	"--eawr-audio", "--eawr-mod-profile", "--eawr-save-dir", "--eawr-digest-cache", "--eawr-shader-store",
	"--eawr-shaders-again", "--eawr-game-root", "--eawr-base-root", "--eawr-steam-patches", "--eawr-shared-files",
	"--eawr-front-end", "--eawr-aa", "--eawr-mod-names-file", "--eawr-skip-patch", "--eawr-debug-console=on",
	"--eawr-debug-console=off", "--eawr-frame-diag", "--eawr-frame-diag-csv",
]

var values: PackedStringArray = []
var error: String = ""


func _init(text: String) -> void:
	var quote: String = ""
	var word: String = ""
	var started: bool = false
	var index: int = 0
	while index < text.length():
		var character: String = text[index]
		index += 1
		if quote.is_empty() and character in [" ", "\t", "\r", "\n"]:
			if started:
				values.append(word)
				word = ""
				started = false
			continue
		started = true
		if character == "\\" and quote != "'":
			# Backslashes are literal except before a double quote. Pairs there encode one backslash.
			var start: int = index - 1
			while index < text.length() and text[index] == "\\":
				index += 1
			var count: int = index - start
			if index == text.length() or text[index] != '"':
				word += "\\".repeat(count)
			else:
				word += "\\".repeat(count >> 1)
				if count % 2 == 1:
					word += '"'
					index += 1
		elif character == quote:
			quote = ""
		elif quote.is_empty() and character in ['"', "'"]:
			quote = character
		else:
			word += character
	if not quote.is_empty():
		error = "Close the quotation mark in Launch arguments."
	elif started:
		values.append(word)
	if error.is_empty():
		error = _validate()
	if not error.is_empty():
		values.clear()


func _validate() -> String:
	# Match profile_arguments in the native launch loop, including UTF-8 byte counts.
	if values.size() > 64:
		return "Enter at most 64 launch arguments."
	var total: int = 0
	for value: String in values:
		var size: int = value.to_utf8_buffer().size()
		if size > 2048:
			return "Each launch argument must fit in 2048 UTF-8 bytes."
		total += size
		if total > 8192:
			return "Launch arguments must fit in 8192 UTF-8 bytes in total."
		for index: int in value.length():
			var code: int = value.unicode_at(index)
			if code < 32 or (code >= 127 and code <= 159):
				return "Remove control characters from Launch arguments."
		if value.begins_with("-eawr-"):
			return "Use two leading hyphens for %s in Launch arguments." % value
		if value.begins_with("--eawr-") and value not in PLAYER_SWITCHES:
			return "Remove %s from Launch arguments to keep your saved game settings." % value
	return ""


## Godot 4.7.2 quotes some Windows arguments without escaping their contents or closing backslashes.
## The native launch loop has its own quoting and can accept these values.
func process_error(platform: String = OS.get_name()) -> String:
	if error.is_empty() and platform == "Windows":
		for value: String in values:
			if value.is_empty() or value.contains('"') or value.ends_with("\\"):
				return ("For direct starts and additional games on Windows, remove empty arguments, "
					+ "literal double quotes and trailing backslashes from Launch arguments.")
	return error


static func for_profile(model: ManagerModel, id: String) -> ProfileArguments:
	return ProfileArguments.new(model.names.launch_arguments(id) if model != null else "")

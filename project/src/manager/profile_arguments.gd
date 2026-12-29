class_name ProfileArguments
extends RefCounted
## Only the native launcher's player_start_requested switches keep saved settings in effect.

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
	for value: String in values:
		if value.begins_with("--eawr-") and value not in PLAYER_SWITCHES:
			error = "Remove %s from Launch arguments to keep your saved game settings." % value
			break
	if not error.is_empty():
		values.clear()


static func for_profile(model: ManagerModel, id: String) -> ProfileArguments:
	return ProfileArguments.new(model.names.launch_arguments(id) if model != null else "")

class_name DiffTokens
extends RefCounted
## The parts of a file that count when two copies are compared. Lua and XML are cut into tokens, so layout, blank
## lines, attribute layout and (unless asked for) comments do not count; spacing inside strings, values and text does.
## Any other text counts line by line with runs of spaces taken as one.

const LUA: String = "(?s)(?<comment>--\\[(?<ceq>=*)\\[.*?\\]\\k<ceq>\\]|--[^\\n]*)" \
	+ "|\\[(?<seq>=*)\\[.*?\\]\\k<seq>\\]|\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'" \
	+ "|[A-Za-z_]\\w*|\\d+(?:[.]\\d+)?(?:[eE][+-]?\\d+)?|[.][.][.]|[.][.]|==|~=|<=|>=|\\S"
const XML: String = "(?s)(?<comment><!--.*?(?:-->|\\z))|(?<cdata><!\\[CDATA\\[.*?(?:\\]\\]>|\\z))|(?<tag><(?:[^<>\"']|\"[^\"]*\"|'[^']*')*>?)|(?<text>[^<]+)"
const XML_TAG: String = "(?s)^<[/?!]?[^\\s/>?]*|[/?]?>|[^\\s=<>/]+\\s*=\\s*(?:\"[^\"]*\"|'[^']*')|[^\\s>]+"
const XML_ATTRIBUTE: String = "^([^\\s=]+)\\s*=\\s*"

## Token texts, and for each the first and last line it stands on (counted from 0).
var values: PackedStringArray = PackedStringArray()
var first: PackedInt32Array = PackedInt32Array()
var last: PackedInt32Array = PackedInt32Array()

var _breaks: PackedInt32Array = PackedInt32Array()


static func read(text: String, path: String, comments: bool) -> DiffTokens:
	var tokens: DiffTokens = DiffTokens.new()
	var at: int = text.find("\n")
	while at >= 0:
		tokens._breaks.append(at)
		at = text.find("\n", at + 1)
	match path.get_extension().to_lower():
		"lua": tokens._lua(text, comments)
		"xml": tokens._xml(text, comments)
		_: tokens._lines(text)
	return tokens


func _lua(text: String, comments: bool) -> void:
	for found: RegExMatch in RegEx.create_from_string(LUA).search_all(text):
		if not found.get_string("comment").is_empty():
			if comments:
				_add(_squeezed(found.get_string()), found.get_start(), found.get_end())
			continue
		_add(found.get_string(), found.get_start(), found.get_end())


func _xml(text: String, comments: bool) -> void:
	var inside: RegEx = RegEx.create_from_string(XML_TAG)
	var attribute: RegEx = RegEx.create_from_string(XML_ATTRIBUTE)
	for found: RegExMatch in RegEx.create_from_string(XML).search_all(text):
		var start: int = found.get_start()
		if not found.get_string("comment").is_empty():
			if comments:
				_add(_squeezed(found.get_string()), start, found.get_end())
		elif not found.get_string("cdata").is_empty():
			# Everything inside CDATA is the value, spaces included.
			_add(found.get_string(), start, found.get_end())
		elif not found.get_string("tag").is_empty():
			for part: RegExMatch in inside.search_all(found.get_string()):
				_add(attribute.sub(part.get_string(), "$1="), start + part.get_start(), start + part.get_end())
		else:
			var value: String = found.get_string().strip_edges()
			if not value.is_empty():
				var from: int = start + found.get_string().find(value)
				_add(value, from, from + value.length())


func _lines(text: String) -> void:
	var number: int = 0
	for line: String in text.split("\n"):
		var value: String = _squeezed(line)
		if not value.is_empty():
			values.append(value)
			first.append(number)
			last.append(number)
		number += 1


func _add(value: String, start: int, end: int) -> void:
	values.append(value)
	first.append(_breaks.bsearch(start))
	last.append(_breaks.bsearch(maxi(start, end - 1)))


static func _squeezed(text: String) -> String:
	return " ".join(text.replace("\t", " ").replace("\n", " ").split(" ", false))

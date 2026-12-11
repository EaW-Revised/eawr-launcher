class_name PlayerWords
extends RefCounted
## What the window says about a service answer (launcher #98): no method names, error codes, profile ids, mod keys or
## file names. The raw form stays in the Copy text (ManagerState.problem_copy), which is the diagnostics export.

const ACTIONS: Dictionary = {
	"profile.save": "Could not save the profile",
	"profile.delete": "Could not delete the profile",
	"profile.get": "Could not open the profile",
	"profile.list": "Could not read the profiles",
	"chain.resolve": "Could not check the mods",
	"chain.check": "Could not check the load order",
	"mods.discover": "Could not look for mods",
	"settings.set_builtin_layer": "Could not switch the built-in Revised layer on",
}
const FALLBACK_ACTION: String = "The mods service reported a problem"
const NOT_LAUNCHABLE: String = "These mods cannot start together."
const DELETED_PROFILE: String = "a deleted profile"
const UNNAMED_PROFILE: String = "an unnamed profile"
const UNNAMED_MOD: String = "Unnamed mod"


## "Could not save the profile" for `profile.save`; a plain sentence for a method this list does not know.
static func action(method: String) -> String:
	return str(ACTIONS.get(method, FALLBACK_ACTION))


## A profile's name. An id no loaded profile carries (deleted while its game runs) never shows as the id.
static func profile_name(profiles: Array[Dictionary], id: String) -> String:
	for profile: Dictionary in profiles:
		if str(profile.get("id", "")) == id:
			var name: String = str(profile.get("name", ""))
			return name if not name.is_empty() else UNNAMED_PROFILE
	return DELETED_PROFILE


## A mod with no known name: a Mods-folder key gives its folder name (`mods:Leaf` -> `Leaf`); any other key
## (a manual folder's `path:<hash>`) reads "Unnamed mod". A Workshop key never reaches here: LayerNames already
## reads it as "Workshop item <id>". A key without a prefix (`base`) is not a mod key and stays as it is.
static func key_fallback(key: String) -> String:
	if key.begins_with("mods:"):
		return key.trim_prefix("mods:")
	return UNNAMED_MOD if key.contains(":") else key


## Where a mod is, in player words, to tell two mods with one name apart: its Mods-folder name or "Workshop item
## <id>"; "" for any other key.
static func where(key: String) -> String:
	if key.begins_with("workshop:"):
		return "Workshop item " + key.trim_prefix("workshop:")
	return key.trim_prefix("mods:") if key.begins_with("mods:") else ""


## Service text with every profile id and mod key the launcher knows replaced by the name the player sees.
static func scrub(text: String, model: ManagerState) -> String:
	if text.is_empty():
		return text
	var replacements: Dictionary = {}
	for profile: Dictionary in model.profiles:
		var id: String = str(profile.get("id", ""))
		if not id.is_empty():
			replacements[id] = "\"%s\"" % profile_name(model.profiles, id)
	for row: Dictionary in model.layer_rows + model.records + ManagerState.rows(model.selected.get("layers")):
		var key: String = str(row.get("key", ""))
		if key.contains(":") and not key.begins_with("workshop:"):
			replacements[key] = model.label_for_key(key)
	var keys: Array = replacements.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	var pattern: RegEx = RegEx.create_from_string("profile-[0-9a-f]{8,}|workshop:(\\d+)|(?<![A-Za-z])layers?(?![A-Za-z])")
	var out: String = ""
	var cursor: int = 0
	while cursor < text.length():
		var found: RegExMatch = pattern.search(text, cursor)
		var at: int = found.get_start() if found != null else text.length()
		var token: String = found.get_string() if found != null else ""
		for key: String in keys:
			var position: int = text.find(key, cursor)
			if position >= 0 and (position < at or (position == at and key.length() > token.length())):
				at = position
				token = key
		if token.is_empty():
			out += text.substr(cursor)
			break
		out += text.substr(cursor, at - cursor)
		if replacements.has(token):
			out += str(replacements[token])
		elif token.begins_with("workshop:"):
			out += model.label_for_key(token)
		elif token.begins_with("profile-"):
			out += DELETED_PROFILE
		else:
			out += "mods" if token == "layers" else "mod"
		cursor = at + token.length()
	return out

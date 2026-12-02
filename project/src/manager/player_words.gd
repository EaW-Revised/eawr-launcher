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
	"settings.set_builtin_layer": "Could not change the built-in mod setting",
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
	var out: String = text
	out = RegEx.create_from_string("(?<![A-Za-z])layers(?![A-Za-z])").sub(out, "mods", true)
	out = RegEx.create_from_string("(?<![A-Za-z])layer(?![A-Za-z])").sub(out, "mod", true)
	for profile: Dictionary in model.profiles:
		var id: String = str(profile.get("id", ""))
		if not id.is_empty() and out.contains(id):
			out = out.replace(id, "\"%s\"" % profile_name(model.profiles, id))
	var keys: Array[String] = []
	for row: Dictionary in model.layer_rows + model.records + ManagerState.rows(model.selected.get("layers")):
		var key: String = str(row.get("key", ""))
		if key.contains(":") and not keys.has(key):
			keys.append(key)
	keys.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	for key: String in keys:
		if not key.begins_with("workshop:"):
			out = out.replace(key, model.label_for_key(key))
	var unknown_profile: RegEx = RegEx.create_from_string("profile-[0-9a-f]{8,}")
	out = unknown_profile.sub(out, DELETED_PROFILE, true)
	var workshop: RegEx = RegEx.create_from_string("workshop:(\\d+)")
	var matches: Array[RegExMatch] = workshop.search_all(out)
	matches.reverse()
	for found: RegExMatch in matches:
		out = out.substr(0, found.get_start()) + model.label_for_key(found.get_string()) + out.substr(found.get_end())
	return out

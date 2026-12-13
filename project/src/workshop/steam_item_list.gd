class_name SteamItemList
extends RefCounted
## The Workshop items to fetch: from pasted links and numbers, and from Steam's own list file of this game's items
## (steamapps/workshop/appworkshop_32470.acf), which marks the subscribed ones. SteamCMD itself cannot list subscriptions.

const FILE_NAME: String = "appworkshop_32470.acf"
const MAX_FILE_BYTES: int = 4194304
const MAX_DEPTH: int = 8


## Every item number in `text`, once each, in its order. Links, numbers and anything between them may be mixed.
static func from_text(text: String) -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	var words: RegEx = RegEx.create_from_string("[^\\s,;]+")
	for word: RegExMatch in words.search_all(text):
		var id: String = WorkshopLookup.collection_id(word.get_string())
		if not id.is_empty() and not ids.has(id):
			ids.append(id)
	return ids


## The subscribed items in Steam's list file, or an empty list when the file is not such a list. The file also holds
## the account's number; only the item numbers leave this function.
static func subscribed(path: String) -> PackedStringArray:
	var ids: PackedStringArray = PackedStringArray()
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_FILE_BYTES:
		return ids
	var root: Dictionary = parse(file.get_buffer(file.get_length()).get_string_from_utf8())
	var list: Dictionary = ManagerState.object(root.get("AppWorkshop"))
	if str(list.get("appid", "")) != SteamCmdPlaces.APP:
		return ids
	var details: Dictionary = ManagerState.object(list.get("WorkshopItemDetails"))
	for id: String in details:
		var owner: String = str(ManagerState.object(details[id]).get("subscribedby", "0"))
		if owner != "0" and not owner.is_empty() and WorkshopLookup.collection_id(id) == id:
			ids.append(id)
	return ids


## Valve's text format: "name" "value" and "name" { ... }. Anything malformed gives {}.
static func parse(text: String) -> Dictionary:
	var token: RegEx = RegEx.create_from_string('"((?:[^"\\\\]|\\\\.)*)"|([{}])')
	var root: Dictionary = {}
	var open: Array[Dictionary] = [root]
	var name: Variant = null
	for found: RegExMatch in token.search_all(text):
		match found.get_string(2):
			"{":
				if name == null or open.size() > MAX_DEPTH:
					return {}
				var inner: Dictionary = {}
				open[-1][name] = inner
				open.append(inner)
				name = null
			"}":
				if name != null or open.size() == 1:
					return {}
				open.pop_back()
			_:
				if name == null:
					name = found.get_string(1)
				else:
					open[-1][name] = found.get_string(1)
					name = null
	return root if open.size() == 1 and name == null else {}

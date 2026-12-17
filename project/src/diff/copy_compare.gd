class_name CopyCompare
extends RefCounted
## Which two copies of a file are compared and as what: shared by the compare window and the counts in the file tree,
## so both show the same numbers.


## {used, opened, others, chosen}: the copy the game uses, row `from_row`'s own copy, the rest, and which of the
## rest stands beside the used one.
static func pick(copies: Array[Dictionary], from_row: String) -> Dictionary:
	var used: Dictionary = {}
	var opened: Dictionary = {}
	var others: Array[Dictionary] = []
	for copy: Dictionary in copies:
		if str(copy.get("state", "")) == "used" and used.is_empty():
			used = copy
		else:
			others.append(copy)
		if str(copy.get("row", "")) == from_row and opened.is_empty():
			opened = copy
	if used.is_empty() and not copies.is_empty():
		used = opened if not opened.is_empty() else copies[0]
		others.erase(used)
	if opened.is_empty():
		opened = used
	var chosen: int = others.find(opened)
	if chosen < 0:
		# The used copy's own mod is open: the next other mod's copy, not a second copy from the same one.
		chosen = 0
		for index: int in others.size():
			if str(others[index].get("row", "")) != str(used.get("row", "")):
				chosen = index
				break
	return {"used": used, "opened": opened, "others": others, "chosen": chosen}


## "table", "sound", "binary", "text", or "" when only the content can tell.
static func kind_of(path: String) -> String:
	var extension: String = path.get_extension().to_lower()
	if extension == "dat":
		return "table"
	if DiffWindow.SOUNDS.has(extension):
		return "sound"
	if DiffWindow.BINARIES.has(extension):
		return "binary"
	return "text" if TextDecode.TEXT_TYPES.has(extension) else ""


static func lines(count: int) -> String:
	return "%s line%s" % [CountText.grouped(count), "" if count == 1 else "s"]

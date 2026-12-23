class_name PatchChanges
extends RefCounted
## The rows under a patched file in the file view: what the patches change in it.


## Adds them and returns how many. Open from the start when a value was taken from another patch, unless the player closed it.
static func add(view: ConflictFilesView, file: TreeItem, section: String, entry: Dictionary) -> int:
	var clash: bool = false
	var wide: bool = view.tree.columns > 3
	var changes: Array[Dictionary] = PatchWords.lines(section, entry, view.layer, view.source)
	for change: Dictionary in changes:
		var row: TreeItem = view.tree.create_item(file)
		var where: String = change["place"]
		var what: String = change["what"]
		var why: String = change["why"]
		var taken: bool = change["clash"]
		clash = clash or taken
		row.set_text(0, ConflictLook.fitted(where, row, view.size.x, wide))
		row.set_metadata(1, where)
		row.set_text(2, what)
		if wide:
			row.set_text(3, why)
		for column: int in view.tree.columns:
			row.set_custom_color(column, PatchWords.CLASH if taken else PatchWords.QUIET)
		ConflictLook.tooltips(row, "\n".join(PackedStringArray([change["address"] if change["address"] != "" else where, what, why])).strip_edges())
		row.set_metadata(0, {"section": section, "change_of": entry})
	file.collapsed = view._opened.get(key(section, entry), clash) != true
	return changes.size()


static func key(section: String, entry: Dictionary) -> String:
	return "%s:%s>%s" % [section, entry.get("path", ""), entry.get("other", "")]

class_name OrderConflicts
extends RefCounted
## What the file index adds to the load order in Advanced mode and, as colours only, in simple mode (game#10289):
## from the clicked row's view, green +N rows it overrides, red -N rows that override it (or leave its files never
## read), yellow both; rows with nothing read are struck through; the official patch rows sit under the mods.

const GREEN: Color = Color("1f5433")
const RED: Color = Color("6a1f1f")
const YELLOW: Color = Color("6b5a12")
const LOCK: String = "🔒"
const PATCH_SECTION: String = "Official patch files (fixed place): beat every mod's .meg files, lose to every mod's loose files"
const NOTHING_READ: String = "Nothing of this mod is read any more: stronger copies cover every file, or the game never reaches the rest."
const PATCH_META: StringName = &"patch_rows_of"
const FIXED_ROWS: Dictionary = {"Empire at War": "base", "Forces of Corruption": "expansion"}


## Decorates the freshly built or re-selected list. Safe to call again: it first takes its own marks off.
static func apply(editor: LoadOrderEditor) -> void:
	var tree: LoadOrderTree = editor._tree
	var root: TreeItem = tree.get_root()
	var source: ServiceConflictSource = editor.model.conflicts
	if root == null:
		return
	var advanced: bool = AdvancedMode.on(editor.model)
	tree.show_counts(advanced and source != null and source.available())
	tree.struck.clear()
	if source == null or not source.ready:
		tree.queue_redraw()
		return
	if advanced:
		_patch_rows(editor, source)
	var current: TreeItem = tree.get_selected()
	var viewed: String = key_of(editor, current) if current != null else ""
	var row: TreeItem = root.get_first_child()
	while row != null:
		var key: String = key_of(editor, row)
		if not key.is_empty():
			_mark(editor, source, row, key, viewed, advanced)
		row = row.get_next()
	PatchRowLine.fit_all(tree)
	tree.queue_redraw()


## The service's row key of a list row; "" for headings.
static func key_of(editor: LoadOrderEditor, row: TreeItem) -> String:
	var meta: Variant = row.get_metadata(0)
	if meta is int:
		var layers: Array[Dictionary] = ManagerState.rows(editor.draft.get("layers"))
		var index: int = meta
		return str(layers[index].get("key", "")) if index < layers.size() else ""
	if meta is String:
		return str(meta)
	if meta == null and row.get_text(LoadOrderTree.COL_SOURCE) == OrderListRows.BASE_GAME:
		return str(FIXED_ROWS.get(row.get_text(LoadOrderTree.COL_NAME), ""))
	return ""


static func _mark(editor: LoadOrderEditor, source: ServiceConflictSource, row: TreeItem, key: String, viewed: String,
		advanced: bool) -> void:
	var tree: LoadOrderTree = editor._tree
	if advanced and not row.get_metadata(0) is int:
		row.set_text(0, LOCK)
	var struck: bool = source.nothing_read(key)
	if struck:
		tree.struck.append(row)
	if row.get_metadata(0) is int:
		_say_why_struck(row, source, key, struck)
	var plus: int = source.beats(viewed, key) if not viewed.is_empty() and key != viewed else 0
	var minus: int = source.beats(key, viewed) if not viewed.is_empty() and key != viewed else 0
	var tone: Color = YELLOW if plus > 0 and minus > 0 else GREEN if plus > 0 else RED
	row.set_meta(PatchRowLine.TONED, plus > 0 or minus > 0)
	var toned: bool = plus > 0 or minus > 0
	if PatchRowLine.is_patch_row(row):
		row.set_meta(PatchRowLine.TONE, tone if toned else Color(0, 0, 0, 0)) # its name cell paints the tone itself, under its text
	for column: int in tree.columns:
		if toned and not (column == LoadOrderTree.COL_NAME and PatchRowLine.is_patch_row(row)):
			row.set_custom_bg_color(column, tone)
		else:
			row.clear_custom_bg_color(column)
	if not tree.counts_shown:
		return
	var parts: PackedStringArray = PackedStringArray()
	var lines: PackedStringArray = PackedStringArray()
	var me: String = source.layer_name(viewed) if not viewed.is_empty() else ""
	var it: String = source.layer_name(key)
	if plus > 0:
		parts.append("+" + CountText.grouped(plus))
		var unread: int = source.never_read_because(viewed, key)
		lines.append("+%s: files %s wins against %s%s" % [CountText.grouped(plus), me, it,
			" (%s of them leave %s's file never read)" % [CountText.grouped(unread), it] if unread > 0 else ""])
	if minus > 0:
		parts.append("-" + CountText.grouped(minus))
		var unread: int = source.never_read_because(key, viewed)
		lines.append("-%s: files %s loses to %s%s" % [CountText.grouped(minus), me, it,
			" (%s of them are never read at all)" % CountText.grouped(unread) if unread > 0 else ""])
	lines.append_array(source.skipped_archives(key))
	row.set_text(LoadOrderTree.COL_COUNTS, "  ".join(parts))
	row.set_tooltip_text(LoadOrderTree.COL_COUNTS, "\n".join(lines))


## Under the name's own tooltip: why the row is struck through. Safe to repeat: an earlier note is taken off first.
static func _say_why_struck(row: TreeItem, source: ServiceConflictSource, key: String, struck: bool) -> void:
	var tip: String = row.get_tooltip_text(LoadOrderTree.COL_NAME)
	var at: int = tip.find(NOTHING_READ)
	if at >= 0:
		tip = tip.substr(0, at).strip_edges(false, true)
	var lines: PackedStringArray = PackedStringArray()
	if not tip.is_empty():
		lines.append(tip)
	if struck:
		lines.append(NOTHING_READ)
		lines.append_array(source.skipped_archives(key))
	row.set_tooltip_text(LoadOrderTree.COL_NAME, "\n".join(lines))


## One row per official patch file name under the mods: whose copy is used. Fixed: no drag, no switch.
static func _patch_rows(editor: LoadOrderEditor, source: ServiceConflictSource) -> void:
	var tree: LoadOrderTree = editor._tree
	var root: TreeItem = tree.get_root()
	var patches: Array[Dictionary] = source.patch_rows()
	var signature: String = JSON.stringify(patches)
	var row: TreeItem = root.get_first_child()
	var present: bool = false
	while row != null:
		present = present or str(row.get_metadata(0)).begins_with("slot:")
		row = row.get_next()
	if present and tree.get_meta(PATCH_META, "") == signature:
		return # still the same: keep the rows (and a selected one)
	# The index changed since the rows were added: they are made again (they are the last rows).
	row = root.get_first_child()
	while row != null:
		var next: TreeItem = row.get_next()
		if row.get_text(0) == PATCH_SECTION or str(row.get_metadata(0)).begins_with("slot:"):
			root.remove_child(row)
			row.free()
		row = next
	tree.set_meta(PATCH_META, signature)
	if patches.is_empty():
		return
	editor.rows_view._section(editor, root, PATCH_SECTION)
	for patch: Dictionary in patches:
		var holder: String = str(patch.get("holder", ""))
		var files: int = int(str(patch.get("files", 0)))
		var used: String = "official copy" if holder == "expansion" else source.layer_name(holder) + "'s copy"
		var added: TreeItem = editor._row(root, "", "Patch slot", "")
		added.set_metadata(0, str(patch.get("row", "")))
		var lines: PackedStringArray = PackedStringArray(["In use: %s, %s file%s." % [used, files, "" if files == 1 else "s"],
			"Beats every mod's .meg files, loses to every mod's loose files."])
		var replaced_copies: Array[Dictionary] = []
		for replaced: Dictionary in ManagerState.rows(patch.get("replaced")):
			var layer: String = str(replaced.get("layer", ""))
			var count: int = int(str(replaced.get("files", 0)))
			lines.append("Not used: %s's copy (%s files)" % [source.layer_name(layer), count])
			replaced_copies.append({"who": "Official copy" if layer == "expansion" else source.layer_name(layer) + "'s copy", "files": count})
		# The name, the badge and the second line are drawn in the cell; only these rows are taller (the tooltip keeps the full text).
		PatchRowLine.attach(tree, added, {"name": str(patch.get("name", "")), "stand_in": patch.get("stand_in", false) == true,
			"used": used, "files": files, "replaced": replaced_copies})
		added.set_tooltip_text(LoadOrderTree.COL_NAME, "\n".join(lines))

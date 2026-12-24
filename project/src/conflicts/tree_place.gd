class_name TreePlace
extends RefCounted
## Rebuilds the file tree without losing the player's place: the selected rows and the scroll position stay.


## The same for the whole file view: selecting rows again sends no signal, so the button that needs a selection is set here.
static func rebuild_view(view: ConflictFilesView) -> void:
	keep(view.tree, view.refresh)
	ConflictLook.patch_button(view.patch, view.selected_files().size())


static func keep(tree: Tree, rebuild: Callable) -> void:
	var selected: Dictionary = {}
	var item: TreeItem = tree.get_next_selected(null)
	while item != null:
		selected[_key(item)] = true
		item = tree.get_next_selected(item)
	var bar: VScrollBar = _scroll_bar(tree)
	var at: float = bar.value if bar != null else 0.0
	rebuild.call()
	item = tree.get_root()
	while item != null and not selected.is_empty():
		var key: String = _key(item)
		if not key.is_empty() and selected.erase(key):
			item.select(0)
		item = item.get_next_in_tree()
	if bar != null and at > 0.0:
		# The bar learns the new length only when the tree draws again.
		_restore.call_deferred(tree, bar, at)


static func _restore(tree: Tree, bar: VScrollBar, at: float) -> void:
	if is_instance_valid(tree) and tree.is_inside_tree():
		await tree.get_tree().process_frame
		bar.value = at


static func _key(item: TreeItem) -> String:
	var meta: Dictionary = ManagerState.object(item.get_metadata(0))
	if meta.has("entry"):
		var entry: Dictionary = ManagerState.object(meta["entry"])
		return "%s|%s|%s" % [meta.get("section", ""), entry.get("path", ""), entry.get("other", "")]
	if meta.has("node"):
		var node: ConflictTree = meta["node"]
		return "%s/%s" % [meta.get("section", ""), node.path]
	return ""


static func _scroll_bar(tree: Tree) -> VScrollBar:
	for child: Node in tree.get_children(true):
		if child is VScrollBar:
			return child
	return null

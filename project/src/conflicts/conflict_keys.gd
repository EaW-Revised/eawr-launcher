class_name ConflictKeys
extends RefCounted
## Arrow keys of the file view's tree. In this selection mode the tree's own Left and Right move between columns
## and open nothing (game#215).


## Right opens a folder (or steps into it when it is open); Left closes it (or steps out to its folder).
static func handle(tree: Tree, event: InputEvent) -> void:
	var item: TreeItem = tree.get_selected()
	if item == null or not event.is_pressed():
		return
	var meta: Dictionary = ManagerState.object(item.get_metadata(0))
	var folder: bool = (meta.has("node") or meta.has("entry")) and item.get_child_count() > 0
	if event.is_action("ui_right", true) and folder:
		if item.collapsed:
			item.collapsed = false
		elif item.get_first_child().get_metadata(0) != null:
			_move_to(tree, item.get_first_child())
		tree.accept_event()
	elif event.is_action("ui_left", true):
		if folder and not item.collapsed:
			item.collapsed = true
			tree.accept_event()
		elif item.get_parent() != tree.get_root():
			_move_to(tree, item.get_parent())
			tree.accept_event()


static func _move_to(tree: Tree, item: TreeItem) -> void:
	tree.deselect_all()
	item.select(0)
	tree.scroll_to_item(item)

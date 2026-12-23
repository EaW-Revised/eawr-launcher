class_name SubmodFeatures
extends AcceptDialog
## The small patches the submods of this load order bring (mods service 1.20): what each one is called, whose it is, whether it
## fits the installed mods, and which files it is merged into. It shows the service's rows and changes nothing. A game
## that is started with a feature that does not fit asks whether to start without it.

const TITLES: Array[String] = ["Feature", "Submod", "State"]
const RATIOS: Array[int] = [4, 3, 2]

var model: ManagerModel
var source: CopySource
## (key: String) -> String: the name of a load order row.
var name_of: Callable = func(key: String) -> String: return key
var summary: Label = Label.new()
var tree: Tree = Tree.new()

var _asked: String = ""


func setup(state: ManagerModel, copies: CopySource) -> void:
	model = state
	source = copies
	title = "Submod features"
	min_size = Vector2i(680, 440)
	var box: VBoxContainer = VBoxContainer.new()
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.custom_minimum_size.x = 640
	box.add_child(summary)
	tree.columns = 3
	tree.hide_root = true
	tree.column_titles_visible = true
	for column: int in TITLES.size():
		tree.set_column_title(column, TITLES[column])
		tree.set_column_expand_ratio(column, RATIOS[column])
		tree.set_column_clip_content(column, true)
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(tree)
	add_child(box)


func available() -> bool:
	return source != null and source.has_patch_files()


func open() -> void:
	_asked = str(model.selected.get("id", ""))
	tree.clear()
	summary.text = "Reading the mods of this profile..."
	popup_centered()
	DialogCentre.keep_centred(self)
	var profile: String = _asked
	source.features(profile, func(result: Dictionary, code: String, message: String) -> void:
		if profile == _asked:
			_show(result, code, message))


func _show(result: Dictionary, code: String, message: String) -> void:
	tree.clear()
	if code == ServiceProtocol.SVC_BUSY:
		summary.text = "The mods service is still reading records. Close this and try again in a moment."
		return
	if not code.is_empty():
		summary.text = "The features could not be read: %s" % message
		return
	var features: Array[Dictionary] = ManagerState.rows(result.get("features"))
	var unfit: int = int(str(result.get("unfit", 0)))
	if features.is_empty():
		summary.text = "No submod in this load order uses patch files."
		return
	summary.text = "%s feature%s from submods, merged into the mods' own files when the game starts." % [
		CountText.grouped(features.size()), "" if features.size() == 1 else "s"]
	if unfit > 0:
		summary.text += " %s of them %s not fit the installed mods. When you press Play, the game asks whether to start without %s." % [
			CountText.grouped(unfit), "does" if unfit == 1 else "do", "it" if unfit == 1 else "them"]
	var root: TreeItem = tree.create_item()
	for feature: Dictionary in features:
		var item: TreeItem = tree.create_item(root)
		var fits: bool = str(feature.get("state", "")) == "fits"
		var layer: String = str(feature.get("layer", ""))
		item.set_text(0, str(feature.get("name", "")))
		item.set_text(1, str(name_of.call(layer)))
		item.set_text(2, "Fits" if fits else "Does not fit")
		if not fits:
			item.set_custom_color(2, ConflictLook.tone("loses"))
			# File and change, the address, what is wrong: one line each, or the end does not fit the window.
			for part: String in str(feature.get("problem", "")).split(": ", false, 2):
				_line(item, part)
		for path: Variant in CopySource.list_of(feature.get("files")):
			_line(item, "Merged into " + str(path))
		for note: Variant in CopySource.list_of(feature.get("notes")):
			_line(item, str(note))
		item.collapsed = fits


## One line below a feature, over all columns; the tooltip keeps what does not fit the window.
func _line(parent: TreeItem, text: String) -> void:
	var row: TreeItem = tree.create_item(parent)
	row.set_text(0, text.replace("\n", " "))
	row.set_tooltip_text(0, text)
	row.set_expand_right(0, true)

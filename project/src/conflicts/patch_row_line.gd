class_name PatchRowLine
extends RefCounted
## The official patch rows of the load list (game#10289, mock v30): the file name with a coloured "empty stand-in" badge after
## it and a grey second line under it ("In use: Remake 4.0's copy, 1 file. ~~Official copy (30 files)~~"), drawn inline in the
## name cell. A Tree has no second line of its own, so the cell is a custom-draw cell and only these rows get a taller
## minimum height (TreeItem.set_custom_minimum_height); mod rows, headings and the base game keep the normal height.
## The second line wraps at the cell width; `fit` sets the height again when the width changes.

const META: StringName = &"patch_line"
const BADGE_TEXT: String = "empty stand-in"
const DIM: Color = Color("9a9a9a")
const BRIGHT: Color = Color("e6e6e6")
const WARN: Color = Color("e8b85a")
const BADGE_EDGE: Color = Color("777777")
const TONED: StringName = &"patch_toned"
## The row's tone (red, green, yellow; transparent = none). A custom-draw cell is not left to the tree's own custom background:
## with it the red row of a selected mod lost every bit of its text in the real window, so the cell paints the tone itself first.
const TONE: StringName = &"patch_tone"
const PAD_TOP: int = 3
const PAD_BOTTOM: int = 4
const LINE_GAP: int = 1
const BADGE_GAP: int = 6
const BADGE_PAD: int = 5
const SUB_SHRINK: int = 2
const BADGE_SHRINK: int = 3


## `info`: {name: String, stand_in: bool, used: String, files: int, replaced: [{who: String, files: int}]}.
static func attach(tree: LoadOrderTree, item: TreeItem, info: Dictionary) -> void:
	item.set_cell_mode(LoadOrderTree.COL_NAME, TreeItem.CELL_MODE_CUSTOM)
	item.set_text(LoadOrderTree.COL_NAME, "")
	item.set_meta(META, info)
	item.set_custom_draw_callback(LoadOrderTree.COL_NAME, draw.bind(tree))
	fit(tree, item)


static func is_patch_row(item: TreeItem) -> bool:
	return item != null and item.has_meta(META)


## The row's file name ("" for any other row).
static func name_of(item: TreeItem) -> String:
	return str(ManagerState.object(item.get_meta(META, {})).get("name", ""))


static func has_badge(item: TreeItem) -> bool:
	return ManagerState.object(item.get_meta(META, {})).get("stand_in", false) == true


## The second line as plain text, struck parts included: "In use: Remake 4.0's copy, 1 file. Official copy (30 files)".
static func second_line(item: TreeItem) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for piece: Dictionary in pieces(ManagerState.object(item.get_meta(META, {}))):
		parts.append(str(piece["text"]))
	return " ".join(parts)


## The second line in pieces: {text, struck}. What is not used is struck through, as in the mock.
static func pieces(info: Dictionary) -> Array[Dictionary]:
	var files: int = int(str(info.get("files", 0)))
	var result: Array[Dictionary] = [{"text": "In use: %s, %s file%s." % [info.get("used", ""), files, "" if files == 1 else "s"], "struck": false}]
	for replaced: Dictionary in ManagerState.rows(info.get("replaced")):
		var count: int = int(str(replaced.get("files", 0)))
		result.append({"text": "%s (%s file%s)" % [replaced.get("who", ""), count, "" if count == 1 else "s"], "struck": true})
	return result


## Sets the row's height from how many lines the second line takes at the name column's width.
static func fit(tree: LoadOrderTree, item: TreeItem) -> void:
	if not is_patch_row(item):
		return
	var info: Dictionary = ManagerState.object(item.get_meta(META, {}))
	var lines: int = layout(tree, info, _text_width(tree)).size()
	var height: int = PAD_TOP + _name_height(tree) + LINE_GAP + lines * _sub_height(tree) + PAD_BOTTOM
	if item.get_custom_minimum_height() != height:
		item.set_custom_minimum_height(height)


## Fits every patch row of the tree (a width change, a new index).
static func fit_all(tree: LoadOrderTree) -> void:
	var root: TreeItem = tree.get_root()
	if root == null:
		return
	var row: TreeItem = root.get_first_child()
	while row != null:
		fit(tree, row)
		row = row.get_next()


## The tone the name cell paints under its text (alpha 0: none).
static func tone_of(item: TreeItem) -> Color:
	var tone: Variant = item.get_meta(TONE, Color(0, 0, 0, 0))
	return tone if tone is Color else Color(0, 0, 0, 0)


static func draw(item: TreeItem, area: Rect2, tree: LoadOrderTree) -> void:
	var info: Dictionary = ManagerState.object(item.get_meta(META, {}))
	var font: Font = tree.get_theme_font("font")
	var size: int = tree.get_theme_font_size("font_size")
	var selected: bool = item.is_selected(LoadOrderTree.COL_NAME)
	var tone: Color = tone_of(item)
	if tone.a > 0.0:
		tree.draw_rect(area, tone)
	var strong: Color = tree.get_theme_color("font_selected_color" if selected else "font_color")
	var left: float = area.position.x + _margin(tree)
	var top: float = area.position.y + PAD_TOP
	var name_text: String = str(info.get("name", ""))
	var name_width: float = font.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	tree.draw_string(font, Vector2(left, top + font.get_ascent(size)), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, strong)
	if tree.struck.has(item):
		var middle: float = top + font.get_height(size) / 2.0
		tree.draw_line(Vector2(left, middle), Vector2(left + name_width, middle), Color(1, 1, 1, 0.8), 1.5)
	var name_height: float = _name_height(tree)
	if info.get("stand_in", false) == true:
		_badge(tree, Vector2(left + name_width + BADGE_GAP, top), name_height)
	var calm: Color = BRIGHT if selected or item.get_meta(TONED, false) == true else DIM
	var sub_font_size: int = _sub_size(tree)
	var y: float = top + name_height + LINE_GAP
	var sub_height: float = _sub_height(tree)
	for line: Array in layout(tree, info, maxf(0.0, area.size.x - 2.0 * _margin(tree))):
		var base: float = y + font.get_ascent(sub_font_size)
		var struck_from: float = -1.0
		var struck_to: float = 0.0
		for word: Dictionary in line:
			var word_x: float = word["x"]
			var word_width: float = word["width"]
			var x: float = left + word_x
			tree.draw_string(font, Vector2(x, base), str(word["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, sub_font_size, calm)
			if word["struck"] == true:
				struck_from = x if struck_from < 0.0 else struck_from
				struck_to = x + word_width
		if struck_from >= 0.0:
			var middle: float = y + sub_height / 2.0
			tree.draw_line(Vector2(struck_from, middle), Vector2(struck_to, middle), calm, 1.0)
		y += sub_height


## The coloured outline after the name: a stand-in that holds the slot but has no files of its own worth reading.
static func _badge(tree: LoadOrderTree, at: Vector2, name_height: float) -> void:
	var font: Font = tree.get_theme_font("font")
	var size: int = maxi(8, tree.get_theme_font_size("font_size") - BADGE_SHRINK)
	var text_size: Vector2 = font.get_string_size(BADGE_TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, size)
	var height: float = font.get_height(size) + 2.0
	var box: Rect2 = Rect2(at.x, at.y + (name_height - height) / 2.0, text_size.x + 2.0 * BADGE_PAD, height)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = WARN
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	tree.draw_style_box(style, box)
	tree.draw_string(font, Vector2(box.position.x + BADGE_PAD, box.position.y + 1.0 + font.get_ascent(size)), BADGE_TEXT,
		HORIZONTAL_ALIGNMENT_LEFT, -1, size, WARN)


## The second line broken into lines at `width`: each a list of {text, x, width, struck} words.
static func layout(tree: LoadOrderTree, info: Dictionary, width: float) -> Array[Array]:
	var font: Font = tree.get_theme_font("font")
	var size: int = _sub_size(tree)
	var space: float = font.get_string_size(" ", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var lines: Array[Array] = [[]]
	var x: float = 0.0
	for piece: Dictionary in pieces(info):
		for word: String in str(piece["text"]).split(" ", false):
			var w: float = font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
			if x > 0.0 and x + w > width:
				lines.append([])
				x = 0.0
			lines[lines.size() - 1].append({"text": word, "x": x, "width": w, "struck": piece["struck"]})
			x += w + space
	return lines


static func _margin(tree: LoadOrderTree) -> float:
	return float(tree.get_theme_constant("h_separation"))


static func _text_width(tree: LoadOrderTree) -> float:
	var width: float = float(tree.get_column_width(LoadOrderTree.COL_NAME))
	if width <= 0.0:
		width = maxf(tree.size.x * 0.5, 200.0) # not laid out yet: `fit_all` runs again when it is
	return maxf(0.0, width - 2.0 * _margin(tree))


static func _name_height(tree: LoadOrderTree) -> int:
	return ceili(tree.get_theme_font("font").get_height(tree.get_theme_font_size("font_size")))


static func _sub_size(tree: LoadOrderTree) -> int:
	return maxi(8, tree.get_theme_font_size("font_size") - SUB_SHRINK)


static func _sub_height(tree: LoadOrderTree) -> int:
	return ceili(tree.get_theme_font("font").get_height(_sub_size(tree)))

class_name DiffPanes
extends HBoxContainer
## The two read-only text columns of the diff window (one column for a file with a single copy). They scroll together.

const REMOVED: Color = Color("4a2222")
const ADDED: Color = Color("1f3f28")
const NO_LINE: Color = Color("252525")
const LUA_WORDS: PackedStringArray = ["and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in",
	"local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"]

var left: CodeEdit = CodeEdit.new()
var right: CodeEdit = CodeEdit.new()

var _syncing: bool = false


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)
	for pane: CodeEdit in [left, right]:
		pane.editable = false
		pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pane.add_theme_font_override("font", MonoFont.font())
		pane.add_theme_font_size_override("font_size", 13)
		pane.add_theme_color_override("font_readonly_color", Color("dddddd"))
		pane.add_gutter(0)
		pane.set_gutter_type(0, TextEdit.GUTTER_TYPE_STRING)
		pane.set_gutter_width(0, 52)
		add_child(pane)
	left.get_v_scroll_bar().value_changed.connect(func(value: float) -> void: _follow(right.get_v_scroll_bar(), value))
	right.get_v_scroll_bar().value_changed.connect(func(value: float) -> void: _follow(left.get_v_scroll_bar(), value))
	left.get_h_scroll_bar().value_changed.connect(func(value: float) -> void: _follow(right.get_h_scroll_bar(), value))
	right.get_h_scroll_bar().value_changed.connect(func(value: float) -> void: _follow(left.get_h_scroll_bar(), value))


## `rows` is FunctionalDiff's rows over the two files' lines.
func show_diff(left_lines: PackedStringArray, right_lines: PackedStringArray, rows: Array, extension: String) -> void:
	var a: PackedStringArray = PackedStringArray()
	var b: PackedStringArray = PackedStringArray()
	for row: Array in rows:
		var from_a: int = row[0]
		var from_b: int = row[1]
		a.append(left_lines[from_a] if from_a >= 0 else "")
		b.append(right_lines[from_b] if from_b >= 0 else "")
	_fill(left, a, extension)
	_fill(right, b, extension)
	for index: int in rows.size():
		var row: Array = rows[index]
		var from_a: int = row[0]
		var from_b: int = row[1]
		var gone: bool = row[2]
		var came: bool = row[3]
		_mark(left, index, from_a, gone, REMOVED)
		_mark(right, index, from_b, came, ADDED)
	left.visible = true


## The .dat view: StringsDiff rows (only the keys that differ).
func show_strings(rows: Array) -> void:
	var a: PackedStringArray = PackedStringArray()
	var b: PackedStringArray = PackedStringArray()
	for row: Array in rows:
		a.append(StringsDiff.line(str(row[0]), row[1]))
		b.append(StringsDiff.line(str(row[0]), row[2]))
	_fill(left, a, "")
	_fill(right, b, "")
	for index: int in rows.size():
		left.set_line_background_color(index, NO_LINE if rows[index][1] == null else REMOVED)
		right.set_line_background_color(index, NO_LINE if rows[index][2] == null else ADDED)
	left.visible = true


func show_plain(lines: PackedStringArray, extension: String) -> void:
	left.visible = false
	_fill(right, lines, extension)
	for index: int in lines.size():
		right.set_line_gutter_text(index, 0, str(index + 1))


## Puts display row `row` in the middle of both columns.
func jump(row: int) -> void:
	for pane: CodeEdit in [left, right]:
		if row < pane.get_line_count():
			pane.set_caret_line(row, false)
			pane.set_line_as_center_visible(row)


func _follow(bar: ScrollBar, value: float) -> void:
	if _syncing:
		return
	_syncing = true
	bar.value = value
	_syncing = false


static func _mark(pane: CodeEdit, row: int, line: int, changed: bool, colour: Color) -> void:
	if line < 0:
		pane.set_line_background_color(row, NO_LINE)
		return
	pane.set_line_gutter_text(row, 0, str(line + 1))
	if changed:
		pane.set_line_background_color(row, colour)


static func _fill(pane: CodeEdit, lines: PackedStringArray, extension: String) -> void:
	pane.syntax_highlighter = highlighter(extension)
	pane.text = "\n".join(lines)
	pane.highlight_current_line = true
	pane.scroll_vertical = 0
	pane.scroll_horizontal = 0


static func highlighter(extension: String) -> CodeHighlighter:
	var kind: String = extension.to_lower()
	if kind != "lua" and kind != "xml":
		return null
	var code: CodeHighlighter = CodeHighlighter.new()
	code.number_color = Color("f78c6c")
	code.symbol_color = Color("cccccc")
	code.function_color = Color("82aaff")
	code.member_variable_color = Color("dddddd")
	code.add_color_region("\"", "\"", Color("a5d6a7"))
	if kind == "lua":
		code.add_color_region("'", "'", Color("a5d6a7"))
		code.add_color_region("--[[", "]]", Color("7f848e"))
		code.add_color_region("--", "", Color("7f848e"), true)
		for word: String in LUA_WORDS:
			code.add_keyword_color(word, Color("c792ea"))
	else:
		code.add_color_region("<!--", "-->", Color("7f848e"))
		code.symbol_color = Color("82aaff")
	return code

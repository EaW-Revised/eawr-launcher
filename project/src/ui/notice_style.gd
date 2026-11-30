class_name NoticeStyle
extends RefCounted
## The message bars under the found line, as v7 draws them (`.msg`): green for a result that worked (z2), red for a
## problem (prob, z4). Other banner messages keep the plain look.

const OK: String = "ok"
const ERROR: String = "error"
const PLAIN: String = "plain"
const FILL: Dictionary = {"ok": Color("2f3d2f"), "error": Color("4a2f2f")}
const BORDER: Dictionary = {"ok": Color("476447"), "error": Color("7a4545")}


static func box(tone: String) -> StyleBox:
	if not FILL.has(tone):
		return StyleBoxEmpty.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = FILL[tone]
	style.border_color = BORDER[tone]
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 12
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style


## The bar around `row` (its PanelContainer parent, when there is one) takes the tone and the row's visibility.
static func apply(row: Control, tone: String) -> void:
	var bar: PanelContainer = row.get_parent() as PanelContainer
	if bar == null:
		return
	bar.visible = row.visible
	bar.add_theme_stylebox_override("panel", box(tone))

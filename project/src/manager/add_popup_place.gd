class_name AddPopupPlace
extends RefCounted
## Where the Add layer / Separator popup opens (owner 11-30, LZ1 0.1.38: it sat centred on the window, half over the
## Load check text, with nothing behind it). It now opens on its own opaque panel right under the "Add…" button,
## inside the load order pane, as wide as that pane: it never covers the Details / Load check side.

const GAP: int = 4
## Narrower than this and the separator row's buttons would clip; the pane is wider at any supported size.
const MIN_WIDTH: int = 440


## The opaque panel style the popup draws behind its rows (also the theme's PopupPanel panel).
static func panel_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.235294, 0.235294, 0.235294, 1)
	style.border_color = Color(0.066667, 0.066667, 0.066667, 1)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(8)
	return style


## Screen rect for the popup: left edge and width of `pane`, top just under `anchor`, kept inside `window_size`.
static func rect_for(anchor: Rect2, pane: Rect2, content_height: int, window_size: Vector2i) -> Rect2i:
	var width: int = maxi(MIN_WIDTH, int(pane.size.x))
	var x: int = clampi(int(pane.position.x), 0, maxi(0, window_size.x - width))
	var y: int = int(anchor.end.y) + GAP
	if y + content_height > window_size.y:
		y = maxi(0, int(anchor.position.y) - GAP - content_height)
	return Rect2i(x, y, width, content_height)


## The popup's real height: its rows' minimum height plus the panel's top and bottom margins.
static func content_height(popup: PopupPanel) -> int:
	popup.add_theme_stylebox_override("panel", panel_style())
	var form: Control = popup.get_child(0) as Control
	var style: StyleBox = popup.get_theme_stylebox("panel")
	var margins: float = style.get_margin(SIDE_TOP) + style.get_margin(SIDE_BOTTOM)
	return int(ceilf(form.get_combined_minimum_size().y + margins)) if form != null else 120


static func open(popup: PopupPanel, anchor: Control, pane: Control) -> void:
	var window_size: Vector2i = Vector2i(anchor.get_viewport_rect().size)
	popup.popup(rect_for(anchor.get_global_rect(), pane.get_global_rect(), content_height(popup), window_size))

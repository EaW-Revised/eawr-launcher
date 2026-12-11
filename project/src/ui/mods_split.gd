class_name ModsSplit
extends RefCounted
## The mods tab's draggable divider: the load order on the left, the Details tabs on the right.
##
## The player's position is remembered per user under KEY in the launcher settings as the LEFT pane's share of the
## width the two panes share (0..1), not as pixels: a share still looks right after the window is resized or opened
## on another screen. Nothing saved uses DEFAULT_SHARE, with room for the load-order controls.
## Whatever is saved or dragged is clamped so neither pane drops below a usable width (MIN_LEFT, MIN_RIGHT, or the
## pane's own minimum when that is larger); on a window too narrow for both, the two minimums share what there is.
## Where there is room, the minimums are what keeps the order buttons on one row and every Details tab whole.

const KEY: String = "split:mods"
const DEFAULT_SHARE: float = 1.15 / (1.15 + 0.85)
## Narrowest usable load order: the tool row plus a list row.
const MIN_LEFT: float = 260.0
## Narrowest usable Details pane (the scene's own minimum for it).
const MIN_RIGHT: float = 330.0

var split: SplitContainer
var left: Control
var right: Control
var store: LayerNames
## The left pane's share of the shared width, always valid.
var share: float = DEFAULT_SHARE
var _dragging: bool = false
## The width the divider was last placed for: a pane that only changes height (the window's other rows) leaves it alone.
var _width: float = -1.0


func _init(container: SplitContainer, first: Control, second: Control, settings: LayerNames) -> void:
	split = container
	left = first
	right = second
	store = settings
	share = share_from(store.ui_value(KEY) if store != null else null)
	split.resized.connect(_resized)
	split.drag_started.connect(func() -> void: _dragging = true)
	split.drag_ended.connect(_dragged)
	apply()


## A saved value as a share: a number strictly between 0 and 1, else the default (a malformed or missing value).
static func share_from(saved: Variant) -> float:
	var value: float = NAN
	if saved is float:
		value = saved
	elif saved is int:
		var whole: int = saved
		value = float(whole)
	if is_finite(value) and value > 0.0 and value < 1.0:
		return value
	return DEFAULT_SHARE


## The left pane's width for `share_of` of `available` pixels, with neither pane under its minimum.
static func left_width(share_of: float, available: float, min_left: float, min_right: float) -> float:
	if available <= 0.0:
		return 0.0
	if available < min_left + min_right:
		return available * min_left / (min_left + min_right)
	return clampf(share_of * available, min_left, available - min_right)


## Puts the divider where `share` says, whatever the window size is now. Safe to call at any time.
func apply() -> void:
	if split.size.x <= 0.0 or right.get_parent() != split: # popped out: the list has the whole width
		return
	_width = split.size.x
	split.split_offset = 0
	_sort()
	var available: float = left.size.x + right.size.x
	var wanted: float = _clamped(share, available)
	split.split_offset = roundi(wanted - left.size.x)
	_sort()


## Only a new width moves the divider, and never while the player is dragging it (the layout around it can resize the
## pane in the middle of a drag, and putting the divider back would undo every step).
func _resized() -> void:
	if not _dragging and split.size.x != _width:
		apply()


func _dragged() -> void:
	_dragging = false
	_sort()
	var available: float = left.size.x + right.size.x
	if available <= 0.0:
		return
	var kept: float = _clamped(left.size.x / available, available)
	share = share_from(snappedf(kept / available, 0.0001))
	if store != null:
		store.set_ui_value(KEY, share)
	if absf(kept - left.size.x) >= 1.0:
		apply()


func _sort() -> void:
	split.notification(Container.NOTIFICATION_SORT_CHILDREN)


## The left pane's width for `share_of` of `available`, kept within the one-row widths when both fit.
func _clamped(share_of: float, available: float) -> float:
	var min_left: float = _minimum(left, MIN_LEFT)
	var min_right: float = _minimum(right, MIN_RIGHT)
	var row_left: float = maxf(min_left, row_width(left.get_node_or_null("OrderActions") as Container))
	var row_right: float = maxf(min_right, tabs_width(right as TabContainer))
	if row_left + row_right <= available:
		return left_width(share_of, available, row_left, row_right)
	return left_width(share_of, available, min_left, min_right)


## The width at which a wrapping row holds all of its shown children on one line.
static func row_width(row: Container) -> float:
	if row == null:
		return 0.0
	var width: float = 0.0
	var shown: int = 0
	for child: Node in row.get_children():
		var control: Control = child as Control
		if control != null and control.visible:
			width += control.get_combined_minimum_size().x
			shown += 1
	var gap: StringName = &"h_separation" if row is HFlowContainer else &"separation"
	return width + row.get_theme_constant(gap) * maxi(shown - 1, 0)


## The width at which the tab bar shows every tab without scroll arrows.
static func tabs_width(tabs: TabContainer) -> float:
	if tabs == null:
		return 0.0
	var bar: TabBar = tabs.get_tab_bar()
	var width: float = tabs.get_theme_constant("side_margin")
	for index: int in bar.tab_count:
		width += bar.get_tab_rect(index).size.x
	return width


func _minimum(pane: Control, floor_width: float) -> float:
	return maxf(floor_width, pane.get_combined_minimum_size().x)

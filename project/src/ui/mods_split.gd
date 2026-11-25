class_name ModsSplit
extends RefCounted
## The mods tab's draggable divider: the load order on the left, the Details tabs on the right.
##
## The player's position is remembered per user under KEY in the launcher settings as the LEFT pane's share of the
## width the two panes share (0..1), not as pixels: a share still looks right after the window is resized or opened
## on another screen. Nothing saved means today's look (DEFAULT_SHARE, the 0.85 : 1.15 ratio the scene always had).
## Whatever is saved or dragged is clamped so neither pane drops below a usable width (MIN_LEFT, MIN_RIGHT, or the
## pane's own minimum when that is larger); on a window too narrow for both, the two minimums share what there is.

const KEY: String = "split:mods"
const DEFAULT_SHARE: float = 0.85 / (0.85 + 1.15)
## Narrowest usable load order: the filter and tool row plus a list row.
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
	if split.size.x <= 0.0:
		return
	_width = split.size.x
	split.split_offset = 0
	_sort()
	var available: float = left.size.x + right.size.x
	var wanted: float = left_width(share, available, _minimum(left, MIN_LEFT), _minimum(right, MIN_RIGHT))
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
	share = share_from(snappedf(left.size.x / available, 0.0001))
	if store != null:
		store.set_ui_value(KEY, share)


func _sort() -> void:
	split.notification(Container.NOTIFICATION_SORT_CHILDREN)


func _minimum(pane: Control, floor_width: float) -> float:
	return maxf(floor_width, pane.get_combined_minimum_size().x)

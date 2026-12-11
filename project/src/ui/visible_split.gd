class_name VisibleSplit
extends HSplitContainer
## An HSplitContainer whose divider can be seen: a thin line the full height with a grip in the middle, brighter
## while the pointer is over it or it is being dragged. The theme's own grabber is a few faint pixels, which the
## owner could not find; this draws over the gap between the two panes and changes nothing about the layout.

const GRIP_WIDTH: float = 6.0
const GRIP_HEIGHT: float = 72.0
## The grip while the pointer is over the divider or drags it: unmistakably different from the resting grip.
const HOT_COLOR: Color = Color(0.45, 0.72, 1.0)
## How far either side of the gap still counts as "on the divider" for the highlight.
const HOT_MARGIN: float = 4.0

## Keeps the divider where the player left it once remember() has been called.
var memory: ModsSplit
## The one pop-out of the whole right-hand tab area, made by remember().
var popout: TabsPopOut
var _hot: bool = false
var _dragging: bool = false


func _ready() -> void:
	sort_children.connect(queue_redraw)
	drag_started.connect(func() -> void: _set_hot(true, true))
	drag_ended.connect(func() -> void: _set_hot(false, false))
	mouse_exited.connect(func() -> void: _set_hot(false, _dragging))
	gui_input.connect(_pointer)


func _draw() -> void:
	var gap: Rect2 = gap_rect()
	if not gap.has_area():
		return
	var ink: Color = get_theme_color("font_color", "Label")
	var lit: bool = _hot or _dragging
	draw_rect(gap, Color(HOT_COLOR if lit else ink, 0.22 if lit else 0.1))
	draw_rect(Rect2(gap.get_center().x - 0.5, gap.position.y, 1.0, gap.size.y), Color(ink, 0.6 if lit else 0.35))
	var height: float = minf(GRIP_HEIGHT, gap.size.y)
	var width: float = minf(GRIP_WIDTH, maxf(gap.size.x - 2.0, 2.0))
	draw_rect(Rect2(gap.get_center().x - width * 0.5, gap.get_center().y - height * 0.5, width, height),
		HOT_COLOR if lit else Color(ink, 0.7))


## Starts remembering the divider position in `names`: the first pane is the load order, the second the Details tabs.
func remember(names: LayerNames) -> void:
	memory = ModsSplit.new(self, get_child(0) as Control, get_child(1) as Control, names)
	if get_child(1) is TabContainer:
		popout = TabsPopOut.new(get_child(1) as TabContainer, names)
		popout.state_changed.connect(memory.apply)
		# The first-run card and a missing game replace the whole split: the tabs come back with it.
		visibility_changed.connect(func() -> void:
			if not visible:
				popout.dock())


## The empty strip between the first two visible panes, where the pointer drags.
func gap_rect() -> Rect2:
	var panes: Array[Control] = []
	for child: Node in get_children():
		var pane: Control = child as Control
		if pane != null and pane.visible:
			panes.append(pane)
	if panes.size() < 2:
		return Rect2()
	var first: Rect2 = panes[0].get_rect()
	var second: Rect2 = panes[1].get_rect()
	return Rect2(first.end.x, 0.0, maxf(second.position.x - first.end.x, 0.0), size.y)


func _pointer(event: InputEvent) -> void:
	var motion: InputEventMouseMotion = event as InputEventMouseMotion
	if motion != null:
		_set_hot(gap_rect().grow_individual(HOT_MARGIN, 0.0, HOT_MARGIN, 0.0).has_point(motion.position), _dragging)


func _set_hot(hot: bool, dragging: bool) -> void:
	if hot != _hot or dragging != _dragging:
		_hot = hot
		_dragging = dragging
		queue_redraw()

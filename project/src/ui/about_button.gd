class_name AboutButton
extends Button
## The header's About button. A small orange dot on its corner says an update is known.

var badge: bool = false:
	set(value):
		badge = value
		queue_redraw()


func _draw() -> void:
	if not badge:
		return
	var centre: Vector2 = Vector2(size.x - 8.0, 8.0)
	draw_circle(centre, 6.0, Color("202020"))
	draw_circle(centre, 4.5, StripStyle.BADGE)

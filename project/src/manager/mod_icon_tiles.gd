class_name ModIconTiles
extends Node
## Initials tiles (owner rule 11-28): rounded muted square, two white capitals. Drawn once per
## (mod, size) in a hidden SubViewport and kept as a texture; nothing is drawn per frame.
## Until the letters are ready (or when the renderer cannot give an image back, as headless)
## the plain coloured square stands in, so the list never waits and never errors.

signal tile_ready(key: String, side: int)

## The built-in Revised layer's placeholder until it has art of its own: a neutral grey tile with one 'R'
## (no game art). Every other key keeps its initials and its hashed colour.
const PLACEHOLDERS: Dictionary = {"builtin:revised": "R"}
const NEUTRAL: Color = Color(0.40, 0.42, 0.45)

var _textures: Dictionary = {}
var _queue: Array[Dictionary] = []
var _running: bool = false
var _viewport: SubViewport
var _canvas: TileCanvas


func texture(key: String, mod_name: String, side: int) -> Texture2D:
	var id: String = "%s|%s|%s" % [key, mod_name, side]
	if _textures.has(id):
		return _textures[id]
	var plain: Image = plain_tile(key, side)
	var placeholder: ImageTexture = ImageTexture.create_from_image(plain)
	_textures[id] = placeholder
	_queue.append({"id": id, "key": key, "name": mod_name, "side": side})
	if is_inside_tree() and not _running:
		_drain.call_deferred()
	return placeholder


static func plain_tile(key: String, side: int) -> Image:
	var image: Image = Image.create(side, side, false, Image.FORMAT_RGBA8)
	var color: Color = color_of(key)
	image.fill(color)
	var radius: int = maxi(2, side / 8)
	for corner: Vector2i in [Vector2i(0, 0), Vector2i(side - 1, 0), Vector2i(0, side - 1), Vector2i(side - 1, side - 1)]:
		for dy: int in radius:
			for dx: int in radius:
				var x: int = dx if corner.x == 0 else side - 1 - dx
				var y: int = dy if corner.y == 0 else side - 1 - dy
				var center: Vector2 = Vector2(radius - 0.5 if corner.x == 0 else side - radius + 0.5, radius - 0.5 if corner.y == 0 else side - radius + 0.5)
				if Vector2(x, y).distance_to(center) > radius:
					image.set_pixel(x, y, Color(color, 0.0))
	return image


static func color_of(key: String) -> Color:
	return NEUTRAL if PLACEHOLDERS.has(key) else ModIconFiles.tile_color(key)


static func text_of(key: String, mod_name: String) -> String:
	return str(PLACEHOLDERS[key]) if PLACEHOLDERS.has(key) else ModIconFiles.initials(mod_name)


func _drain() -> void:
	if _running:
		return
	_running = true
	if _viewport == null:
		_viewport = SubViewport.new()
		_viewport.transparent_bg = true
		_viewport.disable_3d = true
		_viewport.gui_disable_input = true
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_canvas = TileCanvas.new()
		_viewport.add_child(_canvas)
		add_child(_viewport)
	while not _queue.is_empty() and is_inside_tree():
		var item: Dictionary = _queue.pop_front()
		var side: int = int(str(item["side"]))
		_viewport.size = Vector2i(side, side)
		_canvas.setup(str(item["key"]), str(item["name"]), side)
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var image: Image = _viewport.get_texture().get_image() if is_inside_tree() else null
		if image != null and not image.is_empty() and image.get_width() == side:
			_textures[str(item["id"])] = ImageTexture.create_from_image(image)
			tile_ready.emit(str(item["key"]), side)
	_running = false


class TileCanvas extends Control:
	var _key: String = ""
	var _text: String = ""
	var _side: int = 24

	func setup(key: String, mod_name: String, side: int) -> void:
		_key = key
		_text = ModIconTiles.text_of(key, mod_name)
		_side = side
		size = Vector2(side, side)
		queue_redraw()

	func _draw() -> void:
		var box: StyleBoxFlat = StyleBoxFlat.new()
		box.bg_color = ModIconTiles.color_of(_key)
		box.set_corner_radius_all(maxi(2, _side / 8))
		box.anti_aliasing = true
		draw_style_box(box, Rect2(Vector2.ZERO, Vector2(_side, _side)))
		var font: Font = ThemeDB.fallback_font
		var font_size: int = maxi(8, roundi(_side * 0.46))
		var measured: Vector2 = font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var baseline: float = (_side + font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0
		draw_string(font, Vector2((_side - measured.x) / 2.0, baseline), _text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)

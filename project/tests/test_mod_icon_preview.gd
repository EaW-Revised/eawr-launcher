extends IconTestCase
## v7 icon rule 2 (fix wave A): a mod's preview.png is its icon, also at the sizes Workshop previews have.


func _wide_png(width: int, height: int, color: Color) -> PackedByteArray:
	var image: Image = Image.create(width, height, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image.save_png_to_buffer()


func test_a_full_hd_preview_png_is_the_icon_in_both_sizes() -> void:
	var root: String = _folder("preview-fullhd")
	_write(root.path_join("preview.png"), _wide_png(1920, 1080, Color.BLUE))
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "mods:Remake 4.0", "root": root, "icon": ""})
	var small: Image = result["small"]
	var large: Image = result["large"]
	check(small != null and small.get_width() == 24, "24 px list icon from the preview")
	check(large != null and large.get_width() == 120, "120 px Details tile from the preview")
	check(large != null and large.get_pixel(60, 60).b > 0.9, "the preview's own pixels")
	check_equal(result["source"], "preview.png", "source named")
	check_equal(result["dimensions"], Vector2i(1920, 1080), "original size reported")
	store.apply(result)
	check(store.has_picture("mods:Remake 4.0"), "the store hands out the picture, not the initials tile")
	store.free()
	_wipe(root)


func test_a_4k_preview_loads() -> void:
	var root: String = _folder("preview-4k")
	_write(root.path_join("preview.png"), _wide_png(3840, 2160, Color.GREEN))
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "mods:Big", "root": root, "icon": ""})
	check(result["large"] != null, "a 4K preview loads")
	store.free()
	_wipe(root)

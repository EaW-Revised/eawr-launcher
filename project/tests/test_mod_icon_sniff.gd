extends IconTestCase
## Mod pictures are decoded by what the bytes are, not by the file name (AOTR's logo.ico is a BMP renamed to .ico),
## and Refresh makes mods that only have an initials tile look again.


## 2x2, 24 bit, bottom-up BMP: red, green / blue, white. Rows are padded to 4 bytes.
func _bmp() -> PackedByteArray:
	var pixels: PackedByteArray = PackedByteArray()
	for row: Array in [[[255, 0, 0], [255, 255, 255]], [[255, 0, 0], [0, 255, 0]]]:
		for blue_green_red: Array in row:
			pixels.append_array(PackedByteArray([blue_green_red[0], blue_green_red[1], blue_green_red[2]]))
		pixels.append_array(PackedByteArray([0, 0]))
	var head: PackedByteArray = PackedByteArray([0x42, 0x4D])
	head.append_array(_le32(54 + pixels.size()))
	head.append_array(_le32(0))
	head.append_array(_le32(54))
	head.append_array(_le32(40))
	head.append_array(_le32(2))
	head.append_array(_le32(2))
	head.append_array(PackedByteArray([1, 0, 24, 0]))
	head.append_array(_le32(0))
	head.append_array(_le32(pixels.size()))
	head.append_array(_le32(2835))
	head.append_array(_le32(2835))
	head.append_array(_le32(0))
	head.append_array(_le32(0))
	return head + pixels


## 2x2, 8 bit palette BMP like AOTR's logo (256 BGRA entries; index 1 is red), bottom-up, rows padded to 4 bytes.
func _bmp8() -> PackedByteArray:
	var palette: PackedByteArray = PackedByteArray()
	for index: int in 256:
		palette.append_array(PackedByteArray([0, 0, 255, 0]) if index == 1 else PackedByteArray([0, 0, 0, 0]))
	var pixels: PackedByteArray = PackedByteArray([1, 1, 0, 0, 1, 1, 0, 0])
	var head: PackedByteArray = PackedByteArray([0x42, 0x4D])
	head.append_array(_le32(54 + palette.size() + pixels.size()))
	head.append_array(_le32(0))
	head.append_array(_le32(54 + palette.size()))
	head.append_array(_le32(40))
	head.append_array(_le32(2))
	head.append_array(_le32(2))
	head.append_array(PackedByteArray([1, 0, 8, 0]))
	head.append_array(_le32(0))
	head.append_array(_le32(pixels.size()))
	head.append_array(_le32(2835))
	head.append_array(_le32(2835))
	head.append_array(_le32(256))
	head.append_array(_le32(0))
	return head + palette + pixels


func test_sniff_names_each_format_from_its_first_bytes() -> void:
	check_equal(ModIconFiles.sniff(_png(4, Color.RED)), "png", "PNG magic")
	check_equal(ModIconFiles.sniff(PackedByteArray([0xFF, 0xD8, 0xFF, 0xE0, 0, 0])), "jpg", "JPEG magic")
	check_equal(ModIconFiles.sniff(_bmp()), "bmp", "BMP magic")
	check_equal(ModIconFiles.sniff(_ico_with_png(16, Color.RED)), "ico", "ICO magic")
	check_equal(ModIconFiles.sniff("GIF89a".to_ascii_buffer() + PackedByteArray([1, 0, 1, 0])), "gif", "GIF magic")
	check_equal(ModIconFiles.sniff("RIFF".to_ascii_buffer() + _le32(4) + "WEBP".to_ascii_buffer()), "webp", "WEBP magic")
	check_equal(ModIconFiles.sniff("RIFF".to_ascii_buffer() + _le32(4) + "WAVE".to_ascii_buffer()), "", "RIFF that is not WEBP")
	check_equal(ModIconFiles.sniff(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8])), "", "unknown bytes")
	check_equal(ModIconFiles.sniff(PackedByteArray()), "", "empty")
	check_equal(ModIconFiles.sniff(PackedByteArray([0x42])), "", "one byte")


func test_a_bmp_named_ico_decodes() -> void:
	var image: Image = ModIconFiles.decode(_bmp(), "ico")
	check(image != null and image.get_width() == 2 and image.get_height() == 2, "the BMP inside a .ico name decodes")
	var palette: Image = ModIconFiles.decode(_bmp8(), "ico")
	check(palette != null and palette.get_width() == 2, "an 8 bit palette BMP (the AOTR logo's format) decodes")
	var root: String = _folder("bmp-ico")
	_write(root.path_join("logo.ico"), _bmp8())
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "workshop:1397421866", "root": root, "icon": ""})
	check(not _empty(result), "the folder's logo.ico gives a picture")
	check_equal(result["source"], "logo.ico", "source is the file as named")
	check_equal(result["dimensions"], Vector2i(2, 2), "its real size is reported")
	store.free()
	_wipe(root)
	_wipe(BASE.path_join("cache"))


func test_a_png_named_jpg_decodes() -> void:
	var root: String = _folder("png-jpg")
	_write(root.path_join("preview.jpg"), _png(32, Color.RED))
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "mods:PngJpg", "root": root, "icon": ""})
	var small: Image = result["small"]
	check(small != null and small.get_pixel(12, 12).r > 0.9, "a PNG with a .jpg name is read as a PNG")
	store.free()
	_wipe(root)
	_wipe(BASE.path_join("cache"))


func test_junk_named_png_gives_no_icon() -> void:
	var root: String = _folder("junk-png")
	_write(root.path_join("preview.png"), PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]))
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "mods:Junk", "root": root, "icon": ""})
	check(_empty(result), "unknown content is no icon, not an error")
	check(ModIconFiles.decode(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]), "png") == null, "junk claiming png decodes to nothing")
	store.free()
	_wipe(root)
	_wipe(BASE.path_join("cache"))


func test_the_caps_still_apply_to_a_renamed_picture() -> void:
	var wide: PackedByteArray = _png(1, Color.RED)
	var declared: Array[int] = [0, 0, 0xEA, 0x60, 0, 0, 0xEA, 0x60]
	for index: int in 8:
		wide[16 + index] = declared[index]
	check(ModIconFiles.decode(wide, "ico") == null, "a 60000 px PNG named .ico is refused from its header")
	var big: PackedByteArray = _bmp()
	big.resize(ModIconFiles.MAX_BYTES + 1)
	check(ModIconFiles.decode(big, "ico") == null, "an oversize file is refused whatever it is named")


## Runs the jobs the worker thread would run (the store sits outside the tree in tests).
func _finish_jobs(store: ModIconStore) -> void:
	var jobs: Array[Dictionary] = store._jobs.duplicate()
	store._jobs.clear()
	for job: Dictionary in jobs:
		store.apply(store.load_now(job))


func test_refresh_asks_again_for_a_tile_only_mod_and_not_for_a_pictured_one() -> void:
	var pictured: String = _folder("refresh-pictured")
	var bare: String = _folder("refresh-bare")
	_write(pictured.path_join("logo.png"), _png(48, Color.GREEN))
	var store: ModIconStore = _store()
	store.request("mods:Pictured", pictured, "")
	store.request("mods:Bare", bare, "")
	check_equal(store._jobs.size(), 2, "first asks queue both mods")
	_finish_jobs(store)
	check(store.has_picture("mods:Pictured") and not store.has_picture("mods:Bare"), "one mod has a picture, one shows its tile")
	store.request("mods:Pictured", pictured, "")
	store.request("mods:Bare", bare, "")
	check_equal(store._jobs.size(), 0, "asking again without Refresh queues nothing")
	_write(bare.path_join("logo.ico"), _bmp())
	var reads: int = store.disk_reads
	store.forget_pictureless()
	store.request("mods:Pictured", pictured, "")
	check_equal(store._jobs.size(), 0, "Refresh does not re-read a mod that has its picture")
	store.request("mods:Bare", bare, "")
	check_equal(store._jobs.size(), 1, "Refresh looks again for the tile-only mod")
	check_equal(store._jobs[0]["key"], "mods:Bare", "and it is that mod")
	_finish_jobs(store)
	check(store.has_picture("mods:Bare"), "the picture that arrived since is found")
	check(store.disk_reads > reads, "only the tile-only mod read the disk")
	store.free()
	_wipe(pictured)
	_wipe(bare)
	_wipe(BASE.path_join("cache"))


func test_refresh_leaves_a_lookup_still_running_alone() -> void:
	var bare: String = _folder("refresh-running")
	var store: ModIconStore = _store()
	store.request("mods:Running", bare, "")
	store.forget_pictureless()
	store.request("mods:Running", bare, "")
	check_equal(store._jobs.size(), 1, "a lookup that has not finished is not queued twice")
	store.free()
	_wipe(bare)

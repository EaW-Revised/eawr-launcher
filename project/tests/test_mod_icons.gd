extends TestCase
## Mod icons (#8867): initials rule, picture choice, .ico reader, limits, broken or missing files,
## and the cache that keeps the list from touching the disk again.

const BASE: String = "user://test-mod-icons"


func _folder(name: String) -> String:
	var path: String = BASE.path_join(name)
	_wipe(path)
	DirAccess.make_dir_recursive_absolute(path.path_join("Data"))
	return path


func _wipe(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub: String in DirAccess.get_directories_at(path):
		_wipe(path.path_join(sub))
	for file: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _png(side: int, color: Color) -> PackedByteArray:
	var image: Image = Image.create(side, side, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image.save_png_to_buffer()


func _write(path: String, bytes: PackedByteArray) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()


func _ico_with_png(side: int, color: Color) -> PackedByteArray:
	var png: PackedByteArray = _png(side, color)
	var head: PackedByteArray = PackedByteArray([0, 0, 1, 0, 1, 0, side % 256, side % 256, 0, 0, 1, 0, 32, 0])
	head.append_array(_le32(png.size()))
	head.append_array(_le32(22))
	return head + png


func _ico_with_bmp(color: Color) -> PackedByteArray:
	# 2x2, 32 bit, bottom-up, BGRA, then a 1-bit AND mask (4 bytes per row).
	var dib: PackedByteArray = PackedByteArray()
	for value: int in [40, 2, 4, 1 | (32 << 16), 0, 16, 0, 0, 0, 0]:
		dib.append_array(_le32(value) if value != (1 | (32 << 16)) else PackedByteArray([1, 0, 32, 0]))
	for pixel: int in 4:
		dib.append_array(PackedByteArray([int(color.b * 255), int(color.g * 255), int(color.r * 255), 255]))
	dib.append_array(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0]))
	var head: PackedByteArray = PackedByteArray([0, 0, 1, 0, 1, 0, 2, 2, 0, 0, 1, 0, 32, 0])
	head.append_array(_le32(dib.size()))
	head.append_array(_le32(22))
	return head + dib


func _le32(value: int) -> PackedByteArray:
	return PackedByteArray([value & 255, (value >> 8) & 255, (value >> 16) & 255, (value >> 24) & 255])


func _empty(result: Dictionary) -> bool:
	var small: Image = result["small"]
	var large: Image = result["large"]
	return small == null and large == null


func _store() -> ModIconStore:
	var store: ModIconStore = ModIconStore.new()
	store.cache_folder = BASE.path_join("cache")
	return store


func test_initials_rule() -> void:
	check_equal(ModIconFiles.initials("Thrawns Revenge 3.1"), "TR", "two capitals")
	check_equal(ModIconFiles.initials("Fixed Sounds"), "FS", "two capitals, second word")
	check_equal(ModIconFiles.initials("Remake 4.0 FFT patch"), "RF", "first two capitals skip digits")
	check_equal(ModIconFiles.initials("The Clone Wars Mod"), "CW", "leading The is skipped")
	check_equal(ModIconFiles.initials("Revised"), "RE", "one capital: it plus the next letter")
	check_equal(ModIconFiles.initials("gc-lobby-rows"), "GC", "no capitals: first two letters upper-cased")
	check_equal(ModIconFiles.initials("  "), "", "blank name has no letters")
	check_equal(ModIconFiles.initials("The"), "TH", "the word The alone is a name")


func test_tile_colour_is_stable_per_mod() -> void:
	check_equal(ModIconFiles.tile_color("workshop:3387971722"), ModIconFiles.tile_color("workshop:3387971722"), "same mod, same colour")
	check(ModIconFiles.tile_color("workshop:1") != ModIconFiles.tile_color("workshop:2"), "different mods differ")
	check(ModIconFiles.hue("a") >= 0.0 and ModIconFiles.hue("a") < 1.0, "hue is a fraction")


func test_modinfo_icon_path_cannot_leave_the_mod_folder() -> void:
	check_equal(ModIconFiles.safe_relative("Data/icon.ico"), "Data/icon.ico", "relative path is kept")
	check_equal(ModIconFiles.safe_relative("..%sx.png" % char(92)), "", "parent escape refused")
	check_equal(ModIconFiles.safe_relative("a/../../x.png"), "", "embedded parent escape refused")
	check_equal(ModIconFiles.safe_relative("Z" + ":/x.png"), "", "drive path refused")
	check_equal(ModIconFiles.safe_relative("/x.png"), "", "absolute path refused")
	check_equal(ModIconFiles.safe_relative(""), "", "empty is no icon")


func test_ico_with_png_and_with_bmp_both_decode() -> void:
	var inside_png: Image = IcoReader.decode(_ico_with_png(32, Color.RED))
	check(inside_png != null and inside_png.get_width() == 32, "ico holding a PNG decodes")
	var inside_bmp: Image = IcoReader.decode(_ico_with_bmp(Color(0, 1, 0)))
	check(inside_bmp != null and inside_bmp.get_width() == 2, "ico holding a BMP decodes")
	if inside_bmp != null:
		var pixel: Color = inside_bmp.get_pixel(0, 0)
		check(pixel.g > 0.9 and pixel.r < 0.1 and pixel.a > 0.9, "BMP pixel is green and opaque")


func test_broken_ico_and_garbage_decode_to_nothing() -> void:
	check(IcoReader.decode(PackedByteArray()) == null, "empty")
	check(IcoReader.decode(PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23])) == null, "garbage")
	var truncated: PackedByteArray = _ico_with_png(32, Color.RED).slice(0, 40)
	check(IcoReader.decode(truncated) == null, "truncated entry")
	var lying: PackedByteArray = _ico_with_bmp(Color.RED)
	lying[14 + 4] = 255
	check(IcoReader.decode(lying) == null, "size beyond the buffer")


func test_candidates_prefer_modinfo_then_ico_for_list_and_picture_for_details() -> void:
	var root: String = _folder("order")
	_write(root.path_join("TRIcon.ico"), _ico_with_png(32, Color.RED))
	_write(root.path_join("splash.png"), _png(64, Color.BLUE))
	_write(root.path_join("zzz.png"), _png(64, Color.GREEN))
	_write(root.path_join("Data").path_join("icon.ico"), _ico_with_png(16, Color.RED))
	_write(root.path_join("notes.txt"), PackedByteArray([65]))
	_write(root.path_join("movie.tga"), PackedByteArray([65]))
	var list: PackedStringArray = ModIconFiles.candidates(root, "", true)
	check_equal(list.size(), 4, "txt and tga are ignored, Data is looked at")
	check_equal(list[0].get_extension(), "ico", "list prefers .ico")
	check_equal(list[2].get_file(), "splash.png", "named picture before an unnamed one")
	var big: PackedStringArray = ModIconFiles.candidates(root, "", false)
	check_equal(big[0].get_file(), "splash.png", "Details prefers a named picture")
	check_equal(big[big.size() - 1].get_extension(), "ico", "Details has .ico last")
	var named: PackedStringArray = ModIconFiles.candidates(root, "zzz.png", true)
	check_equal(named[0].get_file(), "zzz.png", "modinfo icon wins")
	var missing: PackedStringArray = ModIconFiles.candidates(root, "gone.ico", true)
	check_equal(missing.size(), 4, "a modinfo icon that does not exist is ignored (Thrawn's Revenge case)")
	var escape: PackedStringArray = ModIconFiles.candidates(root, "../../etc/x.png", true)
	check_equal(escape.size(), 4, "an escaping modinfo icon is ignored")
	check_equal(ModIconFiles.candidates(BASE.path_join("nowhere"), "", true).size(), 0, "no folder, no candidates")
	check_equal(ModIconFiles.candidates("", "", true).size(), 0, "no root, no candidates")
	_wipe(root)


func test_load_scales_to_both_sizes_and_reports_the_source() -> void:
	var root: String = _folder("scale")
	_write(root.path_join("Icon.ico"), _ico_with_png(64, Color.RED))
	_write(root.path_join("splash.png"), _png(512, Color.BLUE))
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "workshop:1", "root": root, "icon": ""})
	var small: Image = result["small"]
	var large: Image = result["large"]
	check(small != null and small.get_width() == 24 and small.get_height() == 24, "list image is 24 px")
	check(large != null and large.get_width() == 120 and large.get_height() == 120, "Details image is 120 px")
	check(small.get_pixel(12, 12).r > 0.9, "list uses the .ico (red)")
	check(large.get_pixel(60, 60).b > 0.9, "Details uses the picture (blue)")
	check_equal(result["source"], "splash.png", "Details says where its picture came from")
	store.free()
	_wipe(root)


func test_banner_keeps_its_aspect_ratio() -> void:
	var wide: Image = Image.create(400, 100, false, Image.FORMAT_RGBA8)
	wide.fill(Color.WHITE)
	var fitted: Image = ModIconFiles.fit_square(wide, 120)
	check_equal(fitted.get_width(), 120, "square")
	check(fitted.get_pixel(60, 60).a > 0.9, "banner sits in the middle")
	check(fitted.get_pixel(60, 5).a < 0.1, "padding above is transparent")


func test_limits_missing_and_broken_files_never_error() -> void:
	var root: String = _folder("limits")
	var big: PackedByteArray = _png(32, Color.RED)
	big.resize(ModIconFiles.MAX_BYTES + 1)
	_write(root.path_join("Huge.png"), big)
	_write(root.path_join("Broken.png"), PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25]))
	_write(root.path_join("Tiny.jpg"), PackedByteArray([1, 2]))
	var wide: Image = Image.create(2049, 8, false, Image.FORMAT_RGBA8)
	_write(root.path_join("Wide.png"), wide.save_png_to_buffer())
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "mods:Limits", "root": root, "icon": "Missing.ico"})
	check(_empty(result), "oversize, too wide and broken files all mean no icon")
	check_equal(result["source"], "", "no source")
	var none: Dictionary = store.load_now({"key": "mods:Empty", "root": _folder("empty"), "icon": ""})
	check(_empty(none), "a folder without pictures means no icon")
	var absent: Dictionary = store.load_now({"key": "mods:Gone", "root": BASE.path_join("does-not-exist"), "icon": ""})
	check(_empty(absent), "a folder that is gone means no icon")
	store.free()
	_wipe(root)


func test_a_broken_first_choice_falls_through_to_the_next_picture() -> void:
	var root: String = _folder("fallthrough")
	_write(root.path_join("Bad.ico"), PackedByteArray([0, 0, 1, 0, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9, 9]))
	_write(root.path_join("logo.png"), _png(48, Color.GREEN))
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "mods:F", "root": root, "icon": ""})
	var kept: Image = result["small"]
	check(kept != null and kept.get_pixel(12, 12).g > 0.9, "list falls through the broken .ico to the picture")
	store.free()
	_wipe(root)


func test_second_load_comes_from_the_cache_and_a_changed_file_invalidates_it() -> void:
	var root: String = _folder("cachesrc")
	_write(root.path_join("logo.png"), _png(48, Color.GREEN))
	_wipe(BASE.path_join("cache"))
	var store: ModIconStore = _store()
	var job: Dictionary = {"key": "mods:C", "root": root, "icon": ""}
	store.load_now(job)
	check(store.disk_reads >= 1, "first load reads the original")
	var reads: int = store.disk_reads
	var again: Dictionary = store.load_now(job)
	check_equal(store.disk_reads, reads, "second load does not open the original")
	check(not _empty(again), "cached copies are returned")
	OS.delay_msec(1100)
	_write(root.path_join("logo.png"), _png(48, Color.RED))
	var changed: Dictionary = store.load_now(job)
	check(store.disk_reads > reads, "a changed file is read again")
	var fresh: Image = changed["small"]
	check(fresh != null and fresh.get_pixel(12, 12).r > 0.9, "and the new picture shows")
	store.free()
	_wipe(root)
	_wipe(BASE.path_join("cache"))


func test_store_serves_a_tile_until_the_picture_is_ready_and_never_reloads() -> void:
	var root: String = _folder("serve")
	_write(root.path_join("logo.png"), _png(48, Color.GREEN))
	var store: ModIconStore = _store()
	var tile: Texture2D = store.small_texture("mods:S", "Some Mod")
	check(tile != null and tile.get_width() == 24, "a 24 px tile stands in before the picture is loaded")
	check(not store.has_picture("mods:S"), "no picture yet")
	store.apply(store.load_now({"key": "mods:S", "root": root, "icon": ""}))
	check(store.has_picture("mods:S"), "picture stored")
	check_equal(store.large_texture("mods:S", "Some Mod").get_width(), 120, "Details picture is 120 px")
	check_equal(store.source_of("mods:S"), "logo.png", "source remembered")
	check(store.small_texture("mods:S", "Some Mod") == store.small_texture("mods:S", "Some Mod"), "same texture object every time: no per-draw work")
	store.free()
	_wipe(root)
	_wipe(BASE.path_join("cache"))


func test_plain_tile_has_rounded_corners_and_the_mod_colour() -> void:
	var tile: Image = ModIconTiles.plain_tile("workshop:42", 24)
	check(tile.get_pixel(0, 0).a < 0.1, "corner is transparent")
	check(tile.get_pixel(12, 12).a > 0.9, "middle is filled")
	var wanted: Color = ModIconFiles.tile_color("workshop:42")
	check(absf(tile.get_pixel(12, 12).r - wanted.r) < 0.01 and absf(tile.get_pixel(12, 12).g - wanted.g) < 0.01, "colour comes from the mod id")


func test_idle_store_does_no_work_per_frame() -> void:
	var store: ModIconStore = _store()
	check(not store.is_processing() and not store.is_physics_processing(), "no per-frame callbacks: an idle list costs nothing (#8860)")
	check(not store.tiles.is_processing(), "tile renderer has no per-frame callback either")
	var before: int = store.disk_reads
	for _frame: int in 100:
		store.small_texture("mods:Idle", "Idle Mod")
		store.request("mods:Idle", "", "")
	check_equal(store.disk_reads, before, "asking again and again reads nothing")
	store.free()

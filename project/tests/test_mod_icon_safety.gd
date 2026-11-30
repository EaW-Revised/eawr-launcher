extends IconTestCase
## Mod icon safety (#8867 review): size from the header before any decode, the worker thread's life,
## the bounded cache and links that leave the mod folder.

func _huge(kind: String) -> PackedByteArray:
	var bytes: PackedByteArray = PackedByteArray()
	match kind:
		"png":
			bytes = _png(1, Color.RED)
			var declared: Array[int] = [0, 0, 0xEA, 0x60, 0, 0, 0xEA, 0x60]
			for index: int in 8:
				bytes[16 + index] = declared[index]
		"jpg":
			bytes = PackedByteArray([0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 0, 0, 0xFF, 0xC0, 0, 17, 8, 0xEA, 0x60, 0xEA, 0x60, 3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1])
		"bmp":
			bytes = PackedByteArray([0x42, 0x4D, 0, 0, 0, 0, 0, 0, 0, 0, 54, 0, 0, 0, 40, 0, 0, 0, 0x60, 0xEA, 0, 0, 0x60, 0xEA, 0, 0, 1, 0, 24, 0])
		"webp_x":
			bytes = "RIFF".to_ascii_buffer() + _le32(22) + "WEBP".to_ascii_buffer() + "VP8X".to_ascii_buffer() + _le32(10) + PackedByteArray([0, 0, 0, 0, 0x5F, 0xEA, 0, 0x5F, 0xEA, 0])
		"webp_l":
			bytes = "RIFF".to_ascii_buffer() + _le32(22) + "WEBP".to_ascii_buffer() + "VP8L".to_ascii_buffer() + _le32(5) + PackedByteArray([0x2F]) + _le32(16383 | (16383 << 14)) + PackedByteArray([0, 0, 0, 0, 0])
		"webp_lossy":
			bytes = "RIFF".to_ascii_buffer() + _le32(30) + "WEBP".to_ascii_buffer() + "VP8 ".to_ascii_buffer() + _le32(10) + PackedByteArray([0, 0, 0, 0x9D, 0x01, 0x2A, 0x60, 0xEA, 0x60, 0xEA])
	return bytes


func test_header_size_is_read_before_decoding_and_hostile_sizes_mean_no_icon() -> void:
	var cases: Dictionary = {"png": "png", "jpg": "jpg", "bmp": "bmp", "webp_x": "webp", "webp_l": "webp", "webp_lossy": "webp"}
	for label: String in cases:
		var kind: String = cases[label]
		var bytes: PackedByteArray = _huge(label)
		var size: Vector2i = ModIconFiles.dimensions(bytes, kind)
		check(size.x > ModIconFiles.MAX_SIDE and size.y > ModIconFiles.MAX_SIDE, "%s declares its giant size in the header" % label)
		check(not ModIconFiles.within_limit(bytes, kind), "%s over the cap is refused" % label)
		check(ModIconFiles.decode(bytes, kind) == null, "%s over the cap never reaches a decoder" % label)
	check_equal(ModIconFiles.dimensions(PackedByteArray([1, 2, 3]), "png"), Vector2i.ZERO, "short file has no size")
	check_equal(ModIconFiles.dimensions(_png(8, Color.RED), "tga"), Vector2i.ZERO, "unknown format has no size")
	check(not ModIconFiles.within_limit(PackedByteArray([0xFF, 0xD8, 0xFF]), "jpg"), "truncated JPEG is refused")


func test_normal_pictures_still_load_in_every_format() -> void:
	var png: Image = ModIconFiles.decode(_png(256, Color.RED), "png")
	check(png != null and png.get_width() == 256, "a 256 px png loads")
	var image: Image = Image.create(64, 32, false, Image.FORMAT_RGBA8)
	image.fill(Color.GREEN)
	var jpg: Image = ModIconFiles.decode(image.save_jpg_to_buffer(), "jpg")
	check(jpg != null and jpg.get_width() == 64 and jpg.get_height() == 32, "jpg loads and its header was read")
	var lossless: PackedByteArray = image.save_webp_to_buffer(false, 1.0)
	var webp: Image = ModIconFiles.decode(lossless, "webp")
	check(webp != null and webp.get_width() == 64, "webp loads")
	check_equal(ModIconFiles.dimensions(lossless, "webp"), Vector2i(64, 32), "webp size comes from the header")
	var lossy: PackedByteArray = image.save_webp_to_buffer(true, 0.8)
	check_equal(ModIconFiles.dimensions(lossy, "webp"), Vector2i(64, 32), "lossy webp size comes from the header")


func test_ico_entries_over_256_px_are_refused_before_decoding() -> void:
	var big_png: PackedByteArray = _huge("png")
	var head: PackedByteArray = PackedByteArray([0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 32, 0])
	head.append_array(_le32(big_png.size()))
	head.append_array(_le32(22))
	check(IcoReader.decode(head + big_png) == null, "tiny PNG inside an .ico declaring 60000 px is refused")
	var mid: PackedByteArray = _png(512, Color.RED)
	var mid_head: PackedByteArray = PackedByteArray([0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 32, 0])
	mid_head.append_array(_le32(mid.size()))
	mid_head.append_array(_le32(22))
	check(IcoReader.decode(mid_head + mid) == null, "a 512 px entry is over the .ico maximum")
	var ok: Image = IcoReader.decode(_ico_with_png(255, Color.RED))
	check(ok != null and ok.get_width() == 255, "a normal large icon still loads")
	var dib: PackedByteArray = _ico_with_bmp(Color.RED)
	var wide: PackedByteArray = _le32(120000)
	var tall: PackedByteArray = _le32(240000)
	for index: int in 4:
		dib[22 + 4 + index] = wide[index]
		dib[22 + 8 + index] = tall[index]
	check(IcoReader.decode(dib) == null, "DIB entry declaring 60000 px is refused")


func test_worker_thread_starts_in_the_tree_loads_and_is_joined_on_exit() -> void:
	var root: String = _folder("thread")
	_write(root.path_join("logo.png"), _png(48, Color.GREEN))
	var store: ModIconStore = _store()
	store.request("mods:T", root, "")
	check(store._thread == null, "no thread before the store is in the tree")
	store._enter_tree()
	check(store._thread != null and store._thread.is_started(), "the thread starts once on entering the tree")
	var waited: int = 0
	while waited < 5000:
		store._mutex.lock()
		var ready: bool = not store._done.is_empty()
		store._mutex.unlock()
		if ready:
			break
		OS.delay_msec(20)
		waited += 20
	store._deliver()
	check(store.has_picture("mods:T"), "a request made before the tree was entered is still served")
	store._exit_tree()
	check(store._thread == null, "the thread is joined when the store leaves the tree")
	store._enter_tree()
	check(store._thread != null and not store._quit, "re-entering the tree starts a fresh worker")
	store._exit_tree()
	store.free()
	_wipe(root)
	_wipe(BASE.path_join("cache"))


func test_cache_is_bounded_oldest_pruned_and_only_under_user() -> void:
	var folder: String = BASE.path_join("prune")
	_wipe(folder)
	DirAccess.make_dir_recursive_absolute(folder)
	var store: ModIconStore = _store()
	store.cache_folder = folder
	for index: int in 12:
		_write(folder.path_join("%02d.png" % index), _png(2, Color.RED))
		_write(folder.path_join("%02d.txt" % index), PackedByteArray([1]))
	store.prune_cache(5)
	check_equal(DirAccess.get_files_at(folder).size(), 5 + 12, "five pictures kept; files that are not pictures are never touched")
	store.cache_folder = "/not-under-user"
	store._save(Image.create(2, 2, false, Image.FORMAT_RGBA8), "/not-under-user/x.png")
	check(not FileAccess.file_exists("/not-under-user/x.png"), "nothing is written outside user://")
	store.free()
	_wipe(folder)


func test_icon_behind_a_junction_or_link_is_no_icon() -> void:
	var root: String = _folder("links")
	var outside: String = _folder("links-outside")
	_write(outside.path_join("secret.png"), _png(32, Color.RED))
	if not LinkMaker.make(ProjectSettings.globalize_path(root.path_join("Linked")), ProjectSettings.globalize_path(outside)):
		print("SKIPPED test_icon_behind_a_junction_or_link_is_no_icon: this host or account cannot make a directory link (mklink /J or ln -s failed); the '..' cases still run")
		_wipe(root)
		_wipe(outside)
		return
	_write(root.path_join("plain.png"), _png(32, Color.GREEN))
	check(ModIconFiles.inside_root(root, root.path_join("plain.png")), "a normal file is inside")
	check(not ModIconFiles.inside_root(root, root.path_join("Linked/secret.png")), "a file behind a link is not")
	check(not ModIconFiles.inside_root(root, outside.path_join("secret.png")), "a file elsewhere is not")
	var found: PackedStringArray = ModIconFiles.candidates(root, "Linked/secret.png", true)
	for path: String in found:
		check(not path.contains("Linked"), "candidates never offer a path through a link")
	check(found.has(root.path_join("plain.png")), "the normal picture is still offered")
	DirAccess.remove_absolute(root.path_join("Linked"))
	_wipe(root)
	_wipe(outside)


func test_a_picture_reached_through_dot_dot_is_outside_the_mod_folder() -> void:
	var root: String = _folder("dots")
	var outside: String = _folder("dots-outside")
	_write(outside.path_join("secret.png"), _png(32, Color.RED))
	_write(root.path_join("Data/inner.png"), _png(32, Color.GREEN))
	var escape: String = root.path_join("../dots-outside/secret.png")
	check(FileAccess.file_exists(escape), "the escaping path names a real file")
	check(not ModIconFiles.inside_root(root, escape), "'..' out of the mod folder is refused")
	check(not ModIconFiles.inside_root(root, root.path_join("Data/../../dots-outside/secret.png")), "'..' from a sub folder is refused")
	check(ModIconFiles.inside_root(root, root.path_join("Data/../Data/inner.png")), "'..' that stays inside is fine")
	check(not ModIconFiles.inside_root(root, outside.path_join("secret.png")), "a sibling folder sharing the name prefix is outside")
	# Built with join: the lint refuses share-like literals in tracked text.
	var native: String = ProjectSettings.globalize_path(root).replace("/", "\\")
	check(not ModIconFiles.inside_root(native, native + "\\" + "\\".join(["..", "dots-outside", "secret.png"])), "native backslash '..' is refused")
	check_equal(ModIconFiles.safe_relative("../dots-outside/secret.png"), "", "a modinfo picture path with '..' is dropped")
	check_equal(ModIconFiles.safe_relative("\\".join(["Data", "..", "..", "x.png"])), "", "a backslash '..' modinfo path is dropped")
	var found: PackedStringArray = ModIconFiles.candidates(root, "../dots-outside/secret.png", true)
	for path: String in found:
		check(not path.contains("dots-outside"), "candidates never offer a picture outside the mod folder")
	_wipe(root)
	_wipe(outside)

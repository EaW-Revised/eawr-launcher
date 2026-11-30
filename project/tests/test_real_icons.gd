extends IconTestCase
## v7 fix D (owner 11-30 on LZ1 0.1.38): real icons wherever a file exists. .ico files with several sizes give the
## entry that fits 24 px and 120 px; logo / thumbnail pictures count; the base games' icons come from their exe;
## Revised has a neutral 'R' placeholder tile.


## An .ico holding one PNG entry per side; entry i is filled with colours[i]. Declared sizes use 0 for 256.
func _ico_sizes(sides: Array[int], colours: Array[Color]) -> PackedByteArray:
	var images: Array[PackedByteArray] = []
	for index: int in sides.size():
		images.append(_png(sides[index], colours[index]))
	var head: PackedByteArray = PackedByteArray([0, 0, 1, 0, sides.size(), 0])
	var offset: int = 6 + 16 * sides.size()
	for index: int in sides.size():
		var side: int = sides[index] % 256
		head.append_array(PackedByteArray([side, side, 0, 0, 1, 0, 32, 0]))
		head.append_array(_le32(images[index].size()))
		head.append_array(_le32(offset))
		offset += images[index].size()
	for image: PackedByteArray in images:
		head.append_array(image)
	return head


## A 256x256 32-bit DIB entry with the 0 size bytes the format uses for 256 (the Thrawn's Revenge TRIcon.ico shape).
func _ico_dib_256(colour: Color) -> PackedByteArray:
	var side: int = 256
	var dib: PackedByteArray = PackedByteArray()
	dib.append_array(_le32(40))
	dib.append_array(_le32(side))
	dib.append_array(_le32(side * 2))
	dib.append_array(PackedByteArray([1, 0, 32, 0]))
	for value: int in [0, side * side * 4, 0, 0, 0, 0]:
		dib.append_array(_le32(value))
	var pixel: PackedByteArray = PackedByteArray([int(colour.b * 255), int(colour.g * 255), int(colour.r * 255), 255])
	for index: int in side * side:
		dib.append_array(pixel)
	var mask: PackedByteArray = PackedByteArray()
	mask.resize(side * side / 8)
	dib.append_array(mask)
	var head: PackedByteArray = PackedByteArray([0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 32, 0])
	head.append_array(_le32(dib.size()))
	head.append_array(_le32(22))
	return head + dib


## A minimal PE32 file with one .rsrc section: RT_ICON 1 (a 32 px PNG) and RT_GROUP_ICON 1 naming it.
func _exe_with_icon(colour: Color) -> PackedByteArray:
	var icon: PackedByteArray = _png(32, colour)
	var base: int = 0x1000
	var section: PackedByteArray = PackedByteArray()
	# root: two id entries (RT_ICON 3 -> 32, RT_GROUP_ICON 14 -> 80)
	section.append_array(_dir(2))
	section.append_array(_le32(3) + _le32(0x80000000 | 32))
	section.append_array(_le32(14) + _le32(0x80000000 | 80))
	section.append_array(_dir(1) + _le32(1) + _le32(0x80000000 | 56))
	section.append_array(_dir(1) + _le32(1033) + _le32(128))
	section.append_array(_dir(1) + _le32(1) + _le32(0x80000000 | 104))
	section.append_array(_dir(1) + _le32(1033) + _le32(144))
	var group: PackedByteArray = PackedByteArray([0, 0, 1, 0, 1, 0, 32, 32, 0, 0, 1, 0, 32, 0])
	group.append_array(_le32(icon.size()))
	group.append_array(PackedByteArray([1, 0]))
	section.append_array(_le32(base + 160) + _le32(icon.size()) + _le32(0) + _le32(0))
	section.append_array(_le32(base + 160 + icon.size()) + _le32(group.size()) + _le32(0) + _le32(0))
	section.append_array(icon)
	section.append_array(group)
	var file: PackedByteArray = PackedByteArray()
	file.resize(64)
	file[0] = 0x4D
	file[1] = 0x5A
	file[0x3C] = 64
	file.append_array(PackedByteArray([0x50, 0x45, 0, 0, 0x4C, 0x01, 1, 0]))
	file.append_array(PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 224, 0, 0x02, 0x01]))
	var optional: PackedByteArray = PackedByteArray()
	optional.resize(224)
	optional[0] = 0x0B
	optional[1] = 0x01
	for index: int in 4:
		optional[112 + index] = (base >> (8 * index)) & 255
		optional[116 + index] = (section.size() >> (8 * index)) & 255
	file.append_array(optional)
	var header: PackedByteArray = ".rsrc".to_ascii_buffer()
	header.resize(8)
	for value: int in [section.size(), base, section.size(), 0x200, 0, 0, 0, 0x40000040]:
		header.append_array(_le32(value))
	file.append_array(header)
	file.resize(0x200)
	file.append_array(section)
	return file


func _dir(count: int) -> PackedByteArray:
	var head: PackedByteArray = PackedByteArray()
	head.resize(16)
	head[14] = count
	return head


func test_ico_gives_the_entry_that_fits_each_size() -> void:
	var colours: Array[Color] = [Color.RED, Color.GREEN, Color.BLUE, Color.YELLOW]
	var bytes: PackedByteArray = _ico_sizes([16, 32, 128, 256], colours)
	check_equal(IcoReader.decode(bytes, 24).get_width(), 32, "24 px list icon: the 32 px entry, not a 256 px shrink")
	check_equal(IcoReader.decode(bytes, 120).get_width(), 128, "120 px Details tile: the 128 px entry")
	check_equal(IcoReader.decode(bytes, 16).get_width(), 16, "an exact entry wins")
	check_equal(IcoReader.decode(bytes).get_width(), 256, "no size asked: the largest")
	check_equal(IcoReader.decode(_ico_sizes([16, 32], [Color.RED, Color.GREEN]), 120).get_width(), 32, "none big enough: the largest")


func test_store_reads_each_size_from_its_own_entry() -> void:
	var root: String = _folder("ico-sizes")
	_write(root.path_join("Alliance at War (icon v2).ico"), _ico_sizes([16, 32, 128], [Color.RED, Color.GREEN, Color.BLUE]))
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "workshop:2191440256", "root": root, "icon": ""})
	var small: Image = result["small"]
	var large: Image = result["large"]
	check(small != null and small.get_pixel(12, 12).g > 0.9, "list icon from the 32 px entry (green)")
	check(large != null and large.get_pixel(60, 60).b > 0.9, "Details tile from the 128 px entry (blue)")
	check_equal(result["source"], "Alliance at War (icon v2).ico", "source named")
	store.free()
	_wipe(root)


func test_256_px_dib_entry_decodes() -> void:
	var image: Image = IcoReader.decode(_ico_dib_256(Color(1, 0, 0)), 24)
	check(image != null and image.get_width() == 256, "a 256 px DIB entry (size bytes 0) decodes")
	check(image != null and image.get_pixel(100, 100).r > 0.9 and image.get_pixel(100, 100).a > 0.9, "its own opaque pixels")


func test_picture_names_rank_preview_icon_logo_thumbnail_then_others() -> void:
	var root: String = _folder("names")
	for name: String in ["zz_screen.png", "thumbnail.png", "logo.jpg", "preview.png", "Mod_Icon.png"]:
		_write(root.path_join(name), _png(8, Color.WHITE))
	var big: PackedStringArray = ModIconFiles.candidates(root, "", false)
	var names: PackedStringArray = PackedStringArray()
	for path: String in big:
		names.append(path.get_file())
	check_equal(names, PackedStringArray(["preview.png", "Mod_Icon.png", "logo.jpg", "thumbnail.png", "zz_screen.png"]), "order")
	_wipe(root)
	root = _folder("logo-only")
	_write(root.path_join("logo.jpg"), Image.create(64, 64, false, Image.FORMAT_RGB8).save_jpg_to_buffer())
	var store: ModIconStore = _store()
	var result: Dictionary = store.load_now({"key": "workshop:2046607781", "root": root, "icon": ""})
	check(result["small"] != null, "a mod with only logo.jpg gets it as its icon")
	check_equal(result["source"], "logo.jpg", "source named")
	store.free()
	_wipe(root)


func test_exe_resources_give_the_application_icon() -> void:
	var root: String = _folder("game")
	DirAccess.make_dir_recursive_absolute(root.path_join("GameData"))
	var exe: String = root.path_join("GameData").path_join("sweaw.exe")
	_write(exe, _exe_with_icon(Color.MAGENTA))
	var ico: PackedByteArray = PeIconReader.icon_file(exe)
	check(ico.size() > 22, "the group icon rebuilds as an .ico")
	var image: Image = PeIconReader.load_icon(exe, 24)
	check(image != null and image.get_width() == 32, "its 32 px image decodes")
	var store: ModIconStore = _store()
	# Steam's sweaw.exe is a stub with no icon; StarWarsG.exe beside it has one: the first that gives an icon wins.
	var stub: String = root.path_join("GameData").path_join("stub.exe")
	_write(stub, _exe_with_icon(Color.MAGENTA).slice(0, 0x200))
	var result: Dictionary = store.load_now({"key": OrderListRows.EAW, "files": PackedStringArray([stub, exe])})
	var small: Image = result["small"]
	check(small != null and small.get_pixel(12, 12).r > 0.9 and small.get_pixel(12, 12).b > 0.9, "base row icon from the exe")
	store.free()
	var broken: PackedByteArray = _exe_with_icon(Color.MAGENTA)
	for cut: int in [100, 0x200 + 40, broken.size() - 30]:
		_write(exe, broken.slice(0, cut))
		check(PeIconReader.load_icon(exe, 24) == null, "a cut file gives no icon and no error (%d)" % cut)
	_write(exe, PackedByteArray([0x4D, 0x5A]) + "not a program".to_ascii_buffer())
	check(PeIconReader.icon_file(exe).is_empty(), "garbage gives nothing")
	check(PeIconReader.icon_file(root.path_join("missing.exe")).is_empty(), "a missing file gives nothing")
	_wipe(root)


## Read-only check of the real base games when the host has them (EAWR_EAW_GAME_ROOT); prints SKIPPED otherwise.
func test_real_game_executables_give_icons_when_present() -> void:
	var game: String = OS.get_environment("EAWR_EAW_GAME_ROOT")
	if game.is_empty() or not FileAccess.file_exists(game.path_join("GameData/sweaw.exe")):
		print("SKIPPED test_real_game_executables_give_icons_when_present: EAWR_EAW_GAME_ROOT is not set to a game folder")
		return
	for relative: String in ["GameData/StarWarsG.exe", "corruption/StarWarsG.exe"]:
		if not FileAccess.file_exists(game.path_join(relative)):
			continue
		var small: Image = PeIconReader.load_icon(game.path_join(relative), 24)
		var large: Image = PeIconReader.load_icon(game.path_join(relative), 120)
		check(small != null, relative + " has an icon")
		if small != null and large != null:
			print("real icon %s: %dx%d for 24 px, %dx%d for 120 px" % [relative, small.get_width(), small.get_height(), large.get_width(), large.get_height()])


func test_revised_placeholder_is_a_neutral_r_tile() -> void:
	check_equal(ModIconTiles.text_of(OrderListRows.REVISED, "Revised"), "R", "one R")
	check_equal(ModIconTiles.text_of("mods:Revised Plus", "Revised Plus"), "RP", "mods keep their initials")
	var tile: Image = ModIconTiles.plain_tile(OrderListRows.REVISED, 24)
	var colour: Color = tile.get_pixel(12, 12)
	check(absf(colour.r - colour.g) < 0.05 and absf(colour.g - colour.b) < 0.05, "neutral grey, not a hashed hue: %s" % colour)

extends TestCase
## First frame of a .gif: a valid 1-frame file, an animated one (first frame only), and every way a
## file can be wrong (truncated, oversized header, garbage). Anything wrong is null, never an error.


func _le16(value: int) -> PackedByteArray:
	return PackedByteArray([value & 0xFF, (value >> 8) & 0xFF])


## LZW with no compression: a clear code before every pair of pixels keeps the table from growing.
func _lzw(indices: PackedByteArray, minimum: int) -> PackedByteArray:
	var width: int = minimum + 1
	var clear: int = 1 << minimum
	var out: PackedByteArray = PackedByteArray()
	var buffer: int = 0
	var held: int = 0
	var codes: Array[int] = []
	for at: int in indices.size():
		if at % 2 == 0:
			codes.append(clear)
		codes.append(indices[at])
	codes.append(clear + 1)
	for code: int in codes:
		buffer |= code << held
		held += width
		while held >= 8:
			out.append(buffer & 0xFF)
			buffer >>= 8
			held -= 8
	if held > 0:
		out.append(buffer & 0xFF)
	return out


func _frame(width: int, height: int, indices: PackedByteArray) -> PackedByteArray:
	var data: PackedByteArray = _lzw(indices, 2)
	var out: PackedByteArray = PackedByteArray([0x2C, 0, 0, 0, 0]) + _le16(width) + _le16(height) + PackedByteArray([0, 2, data.size()]) + data
	out.append(0)
	return out


## Two-colour palette: index 0 red, index 1 blue.
func _gif(width: int, height: int, frames: Array[PackedByteArray]) -> PackedByteArray:
	var out: PackedByteArray = "GIF89a".to_ascii_buffer() + _le16(width) + _le16(height) + PackedByteArray([0x80, 0, 0, 255, 0, 0, 0, 0, 255])
	for frame: PackedByteArray in frames:
		out.append_array(PackedByteArray([0x21, 0xF9, 4, 0, 10, 0, 0, 0]))
		out.append_array(frame)
	out.append(0x3B)
	return out


func test_valid_one_frame_gif_decodes() -> void:
	var bytes: PackedByteArray = _gif(2, 2, [_frame(2, 2, PackedByteArray([0, 1, 1, 0]))])
	var image: Image = ModIconFiles.decode(bytes, "gif")
	check(image != null, "a valid gif decodes")
	if image == null:
		return
	check_equal(Vector2i(image.get_width(), image.get_height()), Vector2i(2, 2), "size is the logical screen")
	check_equal(image.get_pixel(0, 0).to_html(false), "ff0000", "pixel 0 uses palette index 0")
	check_equal(image.get_pixel(1, 0).to_html(false), "0000ff", "pixel 1 uses palette index 1")
	check_equal(ModIconFiles.dimensions(bytes, "gif"), Vector2i(2, 2), "size comes from the header")
	var tiny: PackedByteArray = PackedByteArray([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 1, 0, 1, 0, 0x80, 0, 0, 255, 0, 0, 0, 0, 0, 0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, 0x44, 1, 0, 0x3B])
	check(ModIconFiles.decode(tiny, "gif") != null, "the classic 1x1 gif decodes")


func test_animated_gif_shows_only_its_first_frame() -> void:
	var first: PackedByteArray = _frame(2, 2, PackedByteArray([0, 0, 0, 0]))
	var second: PackedByteArray = _frame(2, 2, PackedByteArray([1, 1, 1, 1]))
	var image: Image = ModIconFiles.decode(_gif(2, 2, [first, second]), "gif")
	check(image != null, "an animated gif decodes")
	if image == null:
		return
	for pixel: Vector2i in [Vector2i(0, 0), Vector2i(1, 1)]:
		check_equal(image.get_pixelv(pixel).to_html(false), "ff0000", "first frame only at %s" % pixel)


func test_truncated_oversized_and_garbage_files_are_null() -> void:
	var good: PackedByteArray = _gif(2, 2, [_frame(2, 2, PackedByteArray([0, 1, 1, 0]))])
	for cut: int in [good.size() - 1, good.size() - 8, 30, 20, 13, 6, 0]:
		check(ModIconFiles.decode(good.slice(0, cut), "gif") == null, "truncated at %s bytes is null" % cut)
	var wide: PackedByteArray = good.duplicate()
	wide[6] = 0x01
	wide[7] = 0x10
	check(ModIconFiles.decode(wide, "gif") == null, "a 4097 px wide header is refused")
	var big: PackedByteArray = good.duplicate()
	for at: int in [6, 8]:
		big[at] = 0x00
		big[at + 1] = 0x10
	check_equal(ModIconFiles.dimensions(big, "gif"), Vector2i(4096, 4096), "the header declares 4096 x 4096")
	check(ModIconFiles.decode(big, "gif") == null, "4096 x 4096 is over the pixel bound")
	var zero: PackedByteArray = good.duplicate()
	zero[6] = 0
	zero[7] = 0
	check(ModIconFiles.decode(zero, "gif") == null, "zero width is refused")
	var huge: PackedByteArray = good.duplicate()
	huge.resize(GifReader.MAX_BYTES + 1)
	check(ModIconFiles.decode(huge, "gif") == null, "a file over 8 MiB is refused")
	var garbage: PackedByteArray = PackedByteArray()
	for at: int in 200:
		garbage.append((at * 37 + 11) & 0xFF)
	check(ModIconFiles.decode(garbage, "gif") == null, "garbage bytes are null")
	check(ModIconFiles.decode("GIF89a".to_ascii_buffer() + garbage, "gif") == null, "a gif header with garbage is null")
	var frame_outside: PackedByteArray = _gif(1, 1, [_frame(2, 2, PackedByteArray([0, 1, 1, 0]))])
	check(ModIconFiles.decode(frame_outside, "gif") == null, "a frame larger than the screen is null")


func test_a_gif_mod_picture_is_found_and_read() -> void:
	var folder: String = "user://test-gif-picture"
	DirAccess.make_dir_recursive_absolute(folder)
	var path: String = folder.path_join("logo.gif")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(_gif(2, 2, [_frame(2, 2, PackedByteArray([0, 1, 1, 0]))]))
	file.close()
	check(ModIconFiles.candidates(ProjectSettings.globalize_path(folder), "", false).size() == 1, "gif is a picture candidate")
	check(ModIconFiles.load_image(path) != null, "load_image reads the first frame")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)

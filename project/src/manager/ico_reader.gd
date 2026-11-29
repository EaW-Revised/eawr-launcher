class_name IcoReader
extends RefCounted
## Reads a Windows .ico (Godot cannot). Picks the largest image; an entry is a PNG or a BMP DIB.
## Returns null for anything malformed. Never errors, never reads past the buffer.

## 256 is the format maximum; anything larger is refused before a byte of it is decoded.
const MAX_SIDE: int = 256
const PNG_MAGIC: PackedByteArray = [0x89, 0x50, 0x4E, 0x47]


static func decode(bytes: PackedByteArray) -> Image:
	if bytes.size() < 22 or _u16(bytes, 0) != 0 or _u16(bytes, 2) != 1:
		return null
	var count: int = _u16(bytes, 4)
	if count == 0 or 6 + count * 16 > bytes.size():
		return null
	var best: int = -1
	var best_score: int = -1
	for index: int in count:
		var at: int = 6 + index * 16
		var width: int = bytes[at] if bytes[at] != 0 else 256
		var height: int = bytes[at + 1] if bytes[at + 1] != 0 else 256
		var size: int = _u32(bytes, at + 8)
		var offset: int = _u32(bytes, at + 12)
		if size <= 0 or offset < 6 or offset + size > bytes.size():
			continue
		var score: int = width * height * 64 + _u16(bytes, at + 6)
		if score > best_score:
			best_score = score
			best = index
	if best < 0:
		return null
	var entry: int = 6 + best * 16
	var start: int = _u32(bytes, entry + 12)
	var data: PackedByteArray = bytes.slice(start, start + _u32(bytes, entry + 8))
	if data.slice(0, 4) == PNG_MAGIC:
		if not ModIconFiles.within_limit(data, "png", MAX_SIDE):
			return null
		var png: Image = Image.new()
		return png if png.load_png_from_buffer(data) == OK and _sane(png) else null
	return _dib(data)


static func _dib(data: PackedByteArray) -> Image:
	if data.size() < 40 or _u32(data, 0) < 40:
		return null
	var header: int = _u32(data, 0)
	var width: int = _s32(data, 4)
	var height: int = _s32(data, 8) / 2
	var planes: int = _u16(data, 12)
	var bits: int = _u16(data, 14)
	var compression: int = _u32(data, 16)
	if planes != 1 or width <= 0 or height <= 0 or width > MAX_SIDE or height > MAX_SIDE:
		return null
	if compression != 0 and not (compression == 3 and bits == 32):
		return null
	if not [1, 4, 8, 24, 32].has(bits):
		return null
	var colors: int = _u32(data, 32)
	if bits <= 8 and colors == 0:
		colors = 1 << bits
	var palette_at: int = header + (12 if compression == 3 and header == 40 else 0)
	var pixel_at: int = palette_at + (colors * 4 if bits <= 8 else 0)
	var stride: int = ((width * bits + 31) / 32) * 4
	var mask_stride: int = ((width + 31) / 32) * 4
	if pixel_at + stride * height > data.size():
		return null
	var mask_at: int = pixel_at + stride * height
	var has_mask: bool = mask_at + mask_stride * height <= data.size()
	var out: PackedByteArray = PackedByteArray()
	out.resize(width * height * 4)
	var any_alpha: bool = false
	for y: int in height:
		var source_row: int = pixel_at + (height - 1 - y) * stride
		var mask_row: int = mask_at + (height - 1 - y) * mask_stride
		for x: int in width:
			var r: int = 0
			var g: int = 0
			var b: int = 0
			var a: int = 255
			if bits == 32:
				var p: int = source_row + x * 4
				b = data[p]
				g = data[p + 1]
				r = data[p + 2]
				a = data[p + 3]
				any_alpha = any_alpha or a != 0
			elif bits == 24:
				var p: int = source_row + x * 3
				b = data[p]
				g = data[p + 1]
				r = data[p + 2]
			else:
				var index: int
				if bits == 8:
					index = data[source_row + x]
				elif bits == 4:
					var packed: int = data[source_row + x / 2]
					index = (packed >> 4) if x % 2 == 0 else (packed & 15)
				else:
					index = (data[source_row + x / 8] >> (7 - x % 8)) & 1
				var entry: int = palette_at + index * 4
				if entry + 3 >= data.size():
					return null
				b = data[entry]
				g = data[entry + 1]
				r = data[entry + 2]
			var o: int = (y * width + x) * 4
			out[o] = r
			out[o + 1] = g
			out[o + 2] = b
			out[o + 3] = a
			if bits != 32 and has_mask and ((data[mask_row + x / 8] >> (7 - x % 8)) & 1) == 1:
				out[o + 3] = 0
	if bits == 32 and not any_alpha:
		for index: int in width * height:
			out[index * 4 + 3] = 255
	return Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, out)


static func _sane(image: Image) -> bool:
	return image.get_width() > 0 and image.get_height() > 0 and image.get_width() <= MAX_SIDE and image.get_height() <= MAX_SIDE


static func _u16(bytes: PackedByteArray, at: int) -> int:
	return bytes[at] | (bytes[at + 1] << 8)


static func _u32(bytes: PackedByteArray, at: int) -> int:
	return bytes[at] | (bytes[at + 1] << 8) | (bytes[at + 2] << 16) | (bytes[at + 3] << 24)


static func _s32(bytes: PackedByteArray, at: int) -> int:
	var value: int = _u32(bytes, at)
	return value - 0x100000000 if value >= 0x80000000 else value

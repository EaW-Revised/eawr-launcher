class_name GifReader
extends RefCounted
## Reads the FIRST frame of a .gif (Godot has no GIF importer). Small, strict and bounded:
## every loop advances through the file or through at most 4096 table entries, nothing recurses,
## and anything malformed, truncated or too big returns null (the caller shows the initials tile).

const MAX_BYTES: int = 8 * 1024 * 1024
## Largest side the logical screen may declare; checked before anything is allocated.
const MAX_SIDE: int = 4096
## Bound on decoded pixels (width * height of the logical screen).
const MAX_PIXELS: int = 1024 * 1024
const TABLE: int = 4096


## Declared logical screen size from the header alone, or (0, 0) when it is not a GIF.
static func dimensions(bytes: PackedByteArray) -> Vector2i:
	if bytes.size() < 13 or not _is_gif(bytes):
		return Vector2i.ZERO
	return Vector2i(_u16(bytes, 6), _u16(bytes, 8))


static func decode(bytes: PackedByteArray) -> Image:
	var size: int = bytes.size()
	if size < 14 or size > MAX_BYTES or not _is_gif(bytes):
		return null
	var screen: Vector2i = dimensions(bytes)
	if screen.x < 1 or screen.y < 1 or screen.x > MAX_SIDE or screen.y > MAX_SIDE or screen.x * screen.y > MAX_PIXELS:
		return null
	var at: int = 13
	var palette: PackedByteArray = PackedByteArray()
	if bytes[10] & 0x80:
		var length: int = 3 * (1 << ((bytes[10] & 7) + 1))
		if at + length > size:
			return null
		palette = bytes.slice(at, at + length)
		at += length
	var transparent: int = -1
	while at < size:
		var block: int = bytes[at]
		at += 1
		if block == 0x21:
			if at >= size:
				return null
			var label: int = bytes[at]
			at += 1
			var first: bool = true
			while true:
				if at >= size:
					return null
				var length: int = bytes[at]
				at += 1
				if length == 0:
					break
				if at + length > size:
					return null
				if label == 0xF9 and first and length >= 4 and (bytes[at] & 1) != 0:
					transparent = bytes[at + 3]
				first = false
				at += length
		elif block == 0x2C:
			return _frame(bytes, at, screen, palette, transparent)
		else:
			return null
	return null


static func _frame(bytes: PackedByteArray, start: int, screen: Vector2i, palette: PackedByteArray, transparent: int) -> Image:
	var size: int = bytes.size()
	var at: int = start
	if at + 9 > size:
		return null
	var left: int = _u16(bytes, at)
	var top: int = _u16(bytes, at + 2)
	var width: int = _u16(bytes, at + 4)
	var height: int = _u16(bytes, at + 6)
	var flags: int = bytes[at + 8]
	at += 9
	if width < 1 or height < 1 or left + width > screen.x or top + height > screen.y:
		return null
	if flags & 0x80:
		var length: int = 3 * (1 << ((flags & 7) + 1))
		if at + length > size:
			return null
		palette = bytes.slice(at, at + length)
		at += length
	if palette.is_empty() or at >= size:
		return null
	var minimum: int = bytes[at]
	at += 1
	if minimum < 2 or minimum > 8:
		return null
	var data: PackedByteArray = PackedByteArray()
	while true:
		if at >= size:
			return null
		var length: int = bytes[at]
		at += 1
		if length == 0:
			break
		if at + length > size:
			return null
		data.append_array(bytes.slice(at, at + length))
		at += length
	var indices: PackedByteArray = _lzw(data, minimum, width * height)
	if indices.is_empty():
		return null
	var colors: int = palette.size() / 3
	var rgba: PackedByteArray = PackedByteArray()
	rgba.resize(screen.x * screen.y * 4)
	rgba.fill(0)
	var interlaced: bool = (flags & 0x40) != 0
	for row: int in height:
		var target: int = _row_of(row, height) if interlaced else row
		var source: int = row * width
		var dest: int = ((top + target) * screen.x + left) * 4
		for column: int in width:
			var index: int = indices[source + column]
			if index == transparent or index >= colors:
				dest += 4
				continue
			rgba[dest] = palette[index * 3]
			rgba[dest + 1] = palette[index * 3 + 1]
			rgba[dest + 2] = palette[index * 3 + 2]
			rgba[dest + 3] = 255
			dest += 4
	return Image.create_from_data(screen.x, screen.y, false, Image.FORMAT_RGBA8, rgba)


## Destination row of the `row`-th stored row of an interlaced image.
static func _row_of(row: int, height: int) -> int:
	var passes: Array[Vector2i] = [Vector2i(0, 8), Vector2i(4, 8), Vector2i(2, 4), Vector2i(1, 2)]
	var remaining: int = row
	for pass_info: Vector2i in passes:
		var count: int = (height - pass_info.x + pass_info.y - 1) / pass_info.y if height > pass_info.x else 0
		if remaining < count:
			return pass_info.x + remaining * pass_info.y
		remaining -= count
	return row


## Palette indices of exactly `total` pixels, or an empty array when the data is bad or short.
static func _lzw(data: PackedByteArray, minimum: int, total: int) -> PackedByteArray:
	var clear: int = 1 << minimum
	var finish: int = clear + 1
	var prefix: PackedInt32Array = PackedInt32Array()
	prefix.resize(TABLE)
	var suffix: PackedByteArray = PackedByteArray()
	suffix.resize(TABLE)
	var first_of: PackedByteArray = PackedByteArray()
	first_of.resize(TABLE)
	var lengths: PackedInt32Array = PackedInt32Array()
	lengths.resize(TABLE)
	for index: int in clear:
		suffix[index] = index
		first_of[index] = index
		lengths[index] = 1
	var out: PackedByteArray = PackedByteArray()
	out.resize(total)
	var filled: int = 0
	var next: int = finish + 1
	var bits_wide: int = minimum + 1
	var previous: int = -1
	var buffer: int = 0
	var held: int = 0
	var done: bool = false
	for byte: int in data:
		buffer |= byte << held
		held += 8
		while held >= bits_wide:
			var code: int = buffer & ((1 << bits_wide) - 1)
			buffer >>= bits_wide
			held -= bits_wide
			if code == clear:
				next = finish + 1
				bits_wide = minimum + 1
				previous = -1
				continue
			if code == finish:
				done = true
				break
			var length: int
			var first: int
			if previous == -1:
				if code >= clear:
					return PackedByteArray()
				length = 1
				first = code
			elif code < next:
				length = lengths[code]
				first = first_of[code]
			elif code == next and next < TABLE:
				length = lengths[previous] + 1
				first = first_of[previous]
			else:
				return PackedByteArray()
			var position: int = filled + length - 1
			var node: int = code
			if previous != -1 and code == next:
				if position < total:
					out[position] = first
				position -= 1
				node = previous
				length -= 1
			for _step: int in length:
				if position < total:
					out[position] = suffix[node]
				position -= 1
				node = prefix[node]
			filled += length + (1 if previous != -1 and code == next else 0)
			if previous != -1 and next < TABLE:
				prefix[next] = previous
				suffix[next] = first
				first_of[next] = first_of[previous]
				lengths[next] = lengths[previous] + 1
				next += 1
				if next == (1 << bits_wide) and bits_wide < 12:
					bits_wide += 1
			previous = code
			if filled >= total:
				done = true
				break
		if done:
			break
	return out if filled >= total else PackedByteArray()


static func _is_gif(bytes: PackedByteArray) -> bool:
	var tag: String = bytes.slice(0, 6).get_string_from_ascii()
	return tag == "GIF87a" or tag == "GIF89a"


static func _u16(bytes: PackedByteArray, at: int) -> int:
	return bytes[at] | (bytes[at + 1] << 8)

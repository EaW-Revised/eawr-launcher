class_name ModIconFiles
extends RefCounted
## What picture a mod folder offers and how to read it safely. Pure and offline: two directory
## listings (root and Data), one file read. Anything wrong means "no icon", never an error.

const MAX_BYTES: int = 8 * 1024 * 1024
## Largest side a picture may declare in its header; checked BEFORE any decoder allocates. Workshop previews are
## commonly 1920x1080 or larger (v7 icon rule 2: a mod's preview.png is its icon), so up to 4096 px loads and is
## scaled down once; a 4096x4096 RGBA decode is 64 MiB on the worker thread, never on the main one.
const MAX_SIDE: int = 4096
const PICTURES: PackedStringArray = ["png", "jpg", "jpeg", "webp", "bmp", "gif"]
## Picture-name words, best first: a file named for one ranks before a file named for a later one (preview.png before
## logo.jpg before thumbnail.png); files with none of them come after every named one. "thumb" covers thumbnail.*.
const WORDS: PackedStringArray = ["preview", "icon", "logo", "thumb", "cover", "splash", "promo"]
## One-line switch from the owner rule: true draws nothing instead of an initials tile.
const BLANK_INSTEAD_OF_TILE: bool = false


## First two capitals; one capital gives it plus the next letter; none gives the first two letters.
## A leading "The" is skipped.
static func initials(mod_name: String) -> String:
	var text: String = mod_name.strip_edges()
	if text.to_lower().begins_with("the ") and text.length() > 4:
		text = text.substr(4).strip_edges()
	var caps: PackedStringArray = PackedStringArray()
	var first_cap: int = -1
	for index: int in text.length():
		var letter: String = text[index]
		if letter.to_upper() == letter and letter.to_lower() != letter:
			caps.append(letter)
			if first_cap < 0:
				first_cap = index
	if caps.size() >= 2:
		return caps[0] + caps[1]
	if caps.size() == 1:
		return caps[0] + text.substr(first_cap + 1, 1).to_upper()
	var letters: String = ""
	for index: int in text.length():
		var letter: String = text[index]
		if letter.to_lower() != letter.to_upper() or letter.is_valid_int():
			letters += letter.to_upper()
	return letters.substr(0, 2)


## Same hash as the approved mock-up: the same mod id always gets the same hue.
static func hue(key: String) -> float:
	var h: int = 7
	for code: int in key.to_utf8_buffer():
		h = (h * 31 + code) % 360
	return float(h) / 360.0


static func tile_color(key: String) -> Color:
	return Color.from_hsv(hue(key), 0.44, 0.50)


## Ordered candidate paths for a mod root: the modinfo `icon` first, then the pictures found in the
## root and in Data. List (`list_first`, 24 px): .ico, then named pictures (WORDS order: preview, icon, logo,
## thumbnail, cover, splash, promo), then any other picture. Details (120 px, owner 11-30 "real icons wherever a
## file exists"): a preview picture (v7 icon rule 2), then the mod's .ico, then the other named pictures, then any
## other picture; so Thrawn's Revenge shows TRIcon.ico in both places, not its splash screen.
static func candidates(root: String, modinfo_icon: String, list_first: bool) -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	if root.is_empty():
		return found
	var given: String = safe_relative(modinfo_icon)
	if not given.is_empty() and kind_of(given) != "" and FileAccess.file_exists(root.path_join(given)) 			and inside_root(root, root.path_join(given)):
		found.append(root.path_join(given))
	var icons: PackedStringArray = PackedStringArray()
	var keyed: PackedStringArray = PackedStringArray()
	var others: PackedStringArray = PackedStringArray()
	for folder: String in ["", "Data"]:
		var directory: String = root if folder.is_empty() else root.path_join(folder)
		if not DirAccess.dir_exists_absolute(directory):
			continue
		var files: PackedStringArray = DirAccess.get_files_at(directory)
		files.sort()
		for file_name: String in files:
			var kind: String = kind_of(file_name)
			var path: String = directory.path_join(file_name)
			if kind == "" or not inside_root(root, path):
				continue
			if kind == "ico":
				icons.append(path)
			elif word_rank(file_name) < WORDS.size():
				keyed.append(path)
			else:
				others.append(path)
	keyed = by_word(keyed)
	var previews: PackedStringArray = PackedStringArray()
	var named: PackedStringArray = PackedStringArray()
	for path: String in keyed:
		if word_rank(path.get_file()) == 0:
			previews.append(path)
		else:
			named.append(path)
	var rest: PackedStringArray = (icons + previews + named + others) if list_first else (previews + icons + named + others)
	for path: String in rest:
		if not found.has(path):
			found.append(path)
	return found


## False when the file, or any folder between the mod root and it, is a symlink or junction: such a
## path may lead outside the mod folder, so it offers no icon.
static func inside_root(root: String, path: String) -> bool:
	var base: String = normal(root).trim_suffix("/")
	var full: String = normal(path)
	if not full.begins_with(base + "/"):
		return false
	var directory: DirAccess = DirAccess.open(base)
	if directory == null:
		return false
	var walk: String = base
	for part: String in full.substr(base.length() + 1).split("/"):
		walk = walk.path_join(part)
		if directory.is_link(walk):
			return false
	return true


## One spelling for a path: forward slashes, then simplified. The service sends Windows roots with backslashes and
## simplify_path keeps a drive's own separator only when the path holds no "/", so a backslash root and a file
## joined under it with "/" would otherwise simplify to different prefixes and every picture would look outside
## its mod folder.
static func normal(path: String) -> String:
	return path.replace("\\", "/").simplify_path()


static func kind_of(file_name: String) -> String:
	var extension: String = file_name.get_extension().to_lower()
	if extension == "ico":
		return "ico"
	return extension if PICTURES.has(extension) else ""


## A modinfo path must stay inside the mod folder: no absolute path, no "..", no drive.
static func safe_relative(value: String) -> String:
	var path: String = value.strip_edges().replace("\\", "/")
	if path.is_empty() or path.begins_with("/") or path.contains(":"):
		return ""
	for part: String in path.split("/"):
		if part == "..":
			return ""
	return path


## Index of the first WORDS entry the file name holds; WORDS.size() when it holds none.
static func word_rank(file_name: String) -> int:
	var lowered: String = file_name.get_basename().to_lower()
	for index: int in WORDS.size():
		if lowered.contains(WORDS[index]):
			return index
	return WORDS.size()


## Stable: same-rank files keep their listing order (root before Data, then by name).
static func by_word(paths: PackedStringArray) -> PackedStringArray:
	var ordered: PackedStringArray = PackedStringArray()
	for rank: int in WORDS.size():
		for path: String in paths:
			if word_rank(path.get_file()) == rank:
				ordered.append(path)
	return ordered


## Decoded image, or null: too big, unreadable, broken or not a picture.
## `side` is the size the picture is wanted at; an .ico then gives its best entry for it (IcoReader).
static func load_image(path: String, side: int = 0) -> Image:
	var kind: String = kind_of(path)
	if kind == "":
		return null
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	if file.get_length() > MAX_BYTES or file.get_length() < 8:
		file.close()
		return null
	var bytes: PackedByteArray = file.get_buffer(file.get_length())
	file.close()
	return decode(bytes, kind, side)


## Decodes by what the bytes ARE, not by what the file is called (AOTR's logo.ico is a BMP renamed to .ico). `kind` is
## only the name's claim and is ignored; unknown content gives null. Every cap still applies to the sniffed format.
static func decode(bytes: PackedByteArray, _kind: String = "", side: int = 0) -> Image:
	if bytes.size() > MAX_BYTES:
		return null
	var kind: String = sniff(bytes)
	var image: Image = null
	if kind == "":
		return null
	if kind == "gif":
		# First frame only; the reader carries its own caps (file size, side, pixels).
		return GifReader.decode(bytes)
	if kind == "ico":
		image = IcoReader.decode(bytes, side)
	else:
		if not within_limit(bytes, kind):
			return null
		image = Image.new()
		var error: int = ERR_FILE_UNRECOGNIZED
		match kind:
			"png": error = image.load_png_from_buffer(bytes)
			"jpg": error = image.load_jpg_from_buffer(bytes)
			"webp": error = image.load_webp_from_buffer(bytes)
			"bmp": error = image.load_bmp_from_buffer(bytes)
		if error != OK:
			return null
	if image == null or image.is_empty() or image.get_width() > MAX_SIDE or image.get_height() > MAX_SIDE:
		return null
	return image


## The picture format the first bytes announce ("png", "jpg", "bmp", "ico", "gif", "webp"), or "" for anything else.
static func sniff(bytes: PackedByteArray) -> String:
	if bytes.size() >= 4 and bytes[0] == 0x89 and bytes[1] == 0x50 and bytes[2] == 0x4E and bytes[3] == 0x47:
		return "png"
	if bytes.size() >= 3 and bytes[0] == 0xFF and bytes[1] == 0xD8 and bytes[2] == 0xFF:
		return "jpg"
	if bytes.size() >= 2 and bytes[0] == 0x42 and bytes[1] == 0x4D:
		return "bmp"
	if bytes.size() >= 4 and bytes[0] == 0 and bytes[1] == 0 and bytes[2] == 1 and bytes[3] == 0:
		return "ico"
	if bytes.size() >= 4 and bytes[0] == 0x47 and bytes[1] == 0x49 and bytes[2] == 0x46 and bytes[3] == 0x38:
		return "gif"
	if bytes.size() >= 12 and bytes.slice(0, 4) == "RIFF".to_ascii_buffer() and bytes.slice(8, 12) == "WEBP".to_ascii_buffer():
		return "webp"
	return ""


## True only when the header declares a size from 1 to `limit` on both sides. An unknown or
## unreadable header is false, so a decoder is never called on it.
static func within_limit(bytes: PackedByteArray, kind: String, limit: int = MAX_SIDE) -> bool:
	var size: Vector2i = dimensions(bytes, kind)
	return size.x > 0 and size.y > 0 and size.x <= limit and size.y <= limit


## Declared (width, height) read from the header alone, never decoding. (0, 0) when unknown.
static func dimensions(bytes: PackedByteArray, kind: String) -> Vector2i:
	match kind:
		"png": return _png_size(bytes)
		"jpg", "jpeg": return _jpeg_size(bytes)
		"webp": return _webp_size(bytes)
		"bmp": return _bmp_size(bytes)
		"gif": return GifReader.dimensions(bytes)
	return Vector2i.ZERO


static func _be32(bytes: PackedByteArray, at: int) -> int:
	return (bytes[at] << 24) | (bytes[at + 1] << 16) | (bytes[at + 2] << 8) | bytes[at + 3]


static func _le16(bytes: PackedByteArray, at: int) -> int:
	return bytes[at] | (bytes[at + 1] << 8)


static func _le32(bytes: PackedByteArray, at: int) -> int:
	return bytes[at] | (bytes[at + 1] << 8) | (bytes[at + 2] << 16) | (bytes[at + 3] << 24)


static func _png_size(bytes: PackedByteArray) -> Vector2i:
	if bytes.size() < 24 or bytes.slice(0, 8) != PackedByteArray([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]):
		return Vector2i.ZERO
	if bytes.slice(12, 16) != "IHDR".to_ascii_buffer():
		return Vector2i.ZERO
	return Vector2i(_be32(bytes, 16), _be32(bytes, 20))


static func _bmp_size(bytes: PackedByteArray) -> Vector2i:
	if bytes.size() < 26 or bytes[0] != 0x42 or bytes[1] != 0x4D:
		return Vector2i.ZERO
	var header: int = _le32(bytes, 14)
	if header == 12:
		return Vector2i(_le16(bytes, 18), _le16(bytes, 20))
	if header < 40 or bytes.size() < 26:
		return Vector2i.ZERO
	var width: int = _le32(bytes, 18)
	var height: int = _le32(bytes, 22)
	if width >= 0x80000000:
		width -= 0x100000000
	if height >= 0x80000000:
		height -= 0x100000000
	return Vector2i(width, absi(height))


static func _jpeg_size(bytes: PackedByteArray) -> Vector2i:
	if bytes.size() < 4 or bytes[0] != 0xFF or bytes[1] != 0xD8:
		return Vector2i.ZERO
	var at: int = 2
	while at + 4 <= bytes.size():
		if bytes[at] != 0xFF:
			return Vector2i.ZERO
		var marker: int = bytes[at + 1]
		if marker == 0xFF:
			at += 1
			continue
		if marker == 0x01 or (marker >= 0xD0 and marker <= 0xD9):
			at += 2
			continue
		var length: int = (bytes[at + 2] << 8) | bytes[at + 3]
		var is_frame: bool = marker >= 0xC0 and marker <= 0xCF and marker != 0xC4 and marker != 0xC8 and marker != 0xCC
		if is_frame:
			if at + 9 > bytes.size():
				return Vector2i.ZERO
			return Vector2i((bytes[at + 7] << 8) | bytes[at + 8], (bytes[at + 5] << 8) | bytes[at + 6])
		if length < 2:
			return Vector2i.ZERO
		at += 2 + length
	return Vector2i.ZERO


static func _webp_size(bytes: PackedByteArray) -> Vector2i:
	if bytes.size() < 30 or bytes.slice(0, 4) != "RIFF".to_ascii_buffer() or bytes.slice(8, 12) != "WEBP".to_ascii_buffer():
		return Vector2i.ZERO
	var chunk: String = bytes.slice(12, 16).get_string_from_ascii()
	if chunk == "VP8 ":
		if bytes[23] != 0x9D or bytes[24] != 0x01 or bytes[25] != 0x2A:
			return Vector2i.ZERO
		return Vector2i(_le16(bytes, 26) & 0x3FFF, _le16(bytes, 28) & 0x3FFF)
	if chunk == "VP8L":
		if bytes[20] != 0x2F:
			return Vector2i.ZERO
		var bits: int = _le32(bytes, 21)
		return Vector2i((bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1)
	if chunk == "VP8X":
		var width: int = bytes[24] | (bytes[25] << 8) | (bytes[26] << 16)
		var height: int = bytes[27] | (bytes[28] << 8) | (bytes[29] << 16)
		return Vector2i(width + 1, height + 1)
	return Vector2i.ZERO


## Fit inside a square, keep the aspect ratio, transparent padding.
static func fit_square(source: Image, side: int) -> Image:
	var copy: Image = source.duplicate() as Image
	copy.convert(Image.FORMAT_RGBA8)
	var factor: float = minf(float(side) / copy.get_width(), float(side) / copy.get_height())
	var width: int = maxi(1, roundi(copy.get_width() * factor))
	var height: int = maxi(1, roundi(copy.get_height() * factor))
	copy.resize(width, height, Image.INTERPOLATE_LANCZOS)
	var out: Image = Image.create(side, side, false, Image.FORMAT_RGBA8)
	out.blit_rect(copy, Rect2i(0, 0, width, height), Vector2i((side - width) / 2, (side - height) / 2))
	return out

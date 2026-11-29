class_name ModIconFiles
extends RefCounted
## What picture a mod folder offers and how to read it safely. Pure and offline: two directory
## listings (root and Data), one file read. Anything wrong means "no icon", never an error.

const MAX_BYTES: int = 2 * 1024 * 1024
const MAX_SIDE: int = 2048
const PICTURES: PackedStringArray = ["png", "jpg", "jpeg", "webp", "bmp"]
const WORDS: PackedStringArray = ["icon", "logo", "preview", "cover", "splash", "promo", "thumb"]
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
## root and in Data. `list_first` puts .ico before pictures (24 px list icon); Details wants the
## big picture first.
static func candidates(root: String, modinfo_icon: String, list_first: bool) -> PackedStringArray:
	var found: PackedStringArray = PackedStringArray()
	if root.is_empty():
		return found
	var named: String = safe_relative(modinfo_icon)
	if not named.is_empty() and kind_of(named) != "" and FileAccess.file_exists(root.path_join(named)):
		found.append(root.path_join(named))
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
			if kind == "":
				continue
			if kind == "ico":
				icons.append(path)
			elif _has_word(file_name):
				keyed.append(path)
			else:
				others.append(path)
	var rest: PackedStringArray = (icons + keyed + others) if list_first else (keyed + others + icons)
	for path: String in rest:
		if not found.has(path):
			found.append(path)
	return found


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


static func _has_word(file_name: String) -> bool:
	var lowered: String = file_name.get_basename().to_lower()
	for word: String in WORDS:
		if lowered.contains(word):
			return true
	return false


## Decoded image, or null: too big, unreadable, broken or not a picture.
static func load_image(path: String) -> Image:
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
	return decode(bytes, kind)


static func decode(bytes: PackedByteArray, kind: String) -> Image:
	if bytes.size() > MAX_BYTES:
		return null
	var image: Image = null
	if kind == "ico":
		image = IcoReader.decode(bytes)
	else:
		if kind == "png" and not _png_within_limit(bytes):
			return null
		image = Image.new()
		var error: int = ERR_FILE_UNRECOGNIZED
		match kind:
			"png": error = image.load_png_from_buffer(bytes)
			"jpg", "jpeg": error = image.load_jpg_from_buffer(bytes)
			"webp": error = image.load_webp_from_buffer(bytes)
			"bmp": error = image.load_bmp_from_buffer(bytes)
		if error != OK:
			return null
	if image == null or image.is_empty() or image.get_width() > MAX_SIDE or image.get_height() > MAX_SIDE:
		return null
	return image


static func _png_within_limit(bytes: PackedByteArray) -> bool:
	if bytes.size() < 24:
		return false
	var width: int = (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19]
	var height: int = (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23]
	return width > 0 and height > 0 and width <= MAX_SIDE and height <= MAX_SIDE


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

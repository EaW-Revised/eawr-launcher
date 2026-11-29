class_name IconTestCase
extends TestCase
## Shared fixtures of the mod icon tests: scratch folders, tiny pictures and .ico builders.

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

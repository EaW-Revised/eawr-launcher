class_name PeIconReader
extends RefCounted
## The application icon of a Windows .exe (the base games' sweaw.exe and swfoc.exe), read-only and offline: the
## first RT_GROUP_ICON in the PE resources and its RT_ICON images, rebuilt as an in-memory .ico for IcoReader.
## Only the headers and the resource section are read, never run. Anything malformed means "no icon", never an
## error; every offset is checked against the buffer before it is used.

const RT_ICON: int = 3
const RT_GROUP_ICON: int = 14
## The resource section is read whole; game executables keep theirs well under this.
const MAX_RESOURCES: int = 16 * 1024 * 1024
const MAX_FILE: int = 512 * 1024 * 1024
const MAX_SECTIONS: int = 96


## Decoded icon picked for `side` (IcoReader rules), or null.
static func load_icon(path: String, side: int = 0) -> Image:
	var ico: PackedByteArray = icon_file(path)
	return null if ico.is_empty() else IcoReader.decode(ico, side)


## The first group icon of the file as .ico bytes, or empty.
static func icon_file(path: String) -> PackedByteArray:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return PackedByteArray()
	var length: int = file.get_length()
	if length < 512 or length > MAX_FILE:
		file.close()
		return PackedByteArray()
	var section: Dictionary = _resource_section(file, length)
	var result: PackedByteArray = PackedByteArray()
	if not section.is_empty():
		file.seek(int(str(section["offset"])))
		var data: PackedByteArray = file.get_buffer(int(str(section["size"])))
		result = from_resources(data, int(str(section["rva"])))
	file.close()
	return result


## {offset, size, rva} of the raw section holding the resource directory, or {}.
static func _resource_section(file: FileAccess, length: int) -> Dictionary:
	var dos: PackedByteArray = file.get_buffer(64)
	if dos.size() < 64 or dos[0] != 0x4D or dos[1] != 0x5A:
		return {}
	var pe: int = _u32(dos, 0x3C)
	if pe <= 0 or pe + 24 > length:
		return {}
	file.seek(pe)
	var head: PackedByteArray = file.get_buffer(24)
	if head.size() < 24 or head.slice(0, 4) != PackedByteArray([0x50, 0x45, 0, 0]):
		return {}
	var sections: int = _u16(head, 6)
	var optional_size: int = _u16(head, 20)
	if sections <= 0 or sections > MAX_SECTIONS or optional_size < 96 or pe + 24 + optional_size + sections * 40 > length:
		return {}
	var optional: PackedByteArray = file.get_buffer(optional_size)
	var magic: int = _u16(optional, 0)
	var directories: int = 96 if magic == 0x10B else (112 if magic == 0x20B else -1)
	if directories < 0 or directories + 3 * 8 > optional.size():
		return {}
	var rva: int = _u32(optional, directories + 2 * 8)
	var size: int = _u32(optional, directories + 2 * 8 + 4)
	if rva <= 0 or size <= 0:
		return {}
	var table: PackedByteArray = file.get_buffer(sections * 40)
	for index: int in sections:
		var at: int = index * 40
		var virtual_size: int = _u32(table, at + 8)
		var virtual_address: int = _u32(table, at + 12)
		var raw_size: int = _u32(table, at + 16)
		var raw_at: int = _u32(table, at + 20)
		var span: int = maxi(virtual_size, raw_size)
		if rva >= virtual_address and rva < virtual_address + span:
			var start: int = raw_at + (rva - virtual_address)
			var available: int = mini(raw_size - (rva - virtual_address), length - start)
			if available <= 0 or start < 0:
				return {}
			# The whole raw section from the directory on: icon data may lie past the directory's own size.
			return {"offset": start, "size": mini(available, MAX_RESOURCES), "rva": rva}
	return {}


## .ico bytes from a resource section `data` that starts at relative virtual address `base`.
static func from_resources(data: PackedByteArray, base: int) -> PackedByteArray:
	var groups: Array[int] = _leaf_offsets(data, base, RT_GROUP_ICON)
	if groups.is_empty():
		return PackedByteArray()
	var icons: Dictionary = {}
	for pair: Array in _named_leaves(data, base, RT_ICON):
		icons[int(str(pair[0]))] = int(str(pair[1]))
	var group: PackedByteArray = _leaf_data(data, base, groups[0])
	if group.size() < 6 or _u16(group, 0) != 0 or _u16(group, 2) != 1:
		return PackedByteArray()
	var count: int = _u16(group, 4)
	if count == 0 or 6 + count * 14 > group.size():
		return PackedByteArray()
	var entries: PackedByteArray = PackedByteArray()
	var images: PackedByteArray = PackedByteArray()
	var kept: int = 0
	var pending: Array[Dictionary] = []
	for index: int in count:
		var at: int = 6 + index * 14
		var id: int = _u16(group, at + 12)
		if not icons.has(id):
			continue
		var image: PackedByteArray = _leaf_data(data, base, int(str(icons[id])))
		if image.is_empty():
			continue
		pending.append({"head": group.slice(at, at + 8), "image": image})
		kept += 1
	if kept == 0:
		return PackedByteArray()
	var offset: int = 6 + kept * 16
	for item: Dictionary in pending:
		var image: PackedByteArray = item["image"]
		var head: PackedByteArray = item["head"]
		entries.append_array(head)
		entries.append_array(_le32(image.size()))
		entries.append_array(_le32(offset))
		images.append_array(image)
		offset += image.size()
	var out: PackedByteArray = PackedByteArray([0, 0, 1, 0, kept & 255, (kept >> 8) & 255])
	out.append_array(entries)
	out.append_array(images)
	return out


## Data-entry offsets (into `data`) of every resource of `type`, in directory order.
static func _leaf_offsets(data: PackedByteArray, base: int, type: int) -> Array[int]:
	var found: Array[int] = []
	for pair: Array in _named_leaves(data, base, type):
		found.append(int(str(pair[1])))
	return found


## [id, data-entry offset] for every resource of `type` (first language of each).
static func _named_leaves(data: PackedByteArray, base: int, type: int) -> Array[Array]:
	var leaves: Array[Array] = []
	var types: int = _subdirectory(data, 0, type)
	if types < 0:
		return leaves
	for entry: Vector2i in _entries(data, types):
		var target: int = entry.y
		if (target & 0x80000000) == 0:
			continue
		var languages: Array[Vector2i] = _entries(data, target & 0x7FFFFFFF)
		if languages.is_empty() or (languages[0].y & 0x80000000) != 0:
			continue
		leaves.append([entry.x, languages[0].y])
	return leaves


## Offset of the subdirectory for numeric id `id` in the directory at `at`, or -1.
static func _subdirectory(data: PackedByteArray, at: int, id: int) -> int:
	for entry: Vector2i in _entries(data, at):
		if entry.x == id and (entry.y & 0x80000000) != 0:
			return entry.y & 0x7FFFFFFF
	return -1


## (name-or-id, offset-to-data) of a directory's entries; named entries keep their id field (high bit set).
static func _entries(data: PackedByteArray, at: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if at < 0 or at + 16 > data.size():
		return out
	var count: int = _u16(data, at + 12) + _u16(data, at + 14)
	for index: int in mini(count, 4096):
		var entry: int = at + 16 + index * 8
		if entry + 8 > data.size():
			break
		out.append(Vector2i(_u32(data, entry), _u32(data, entry + 4)))
	return out


## The bytes a data entry points at, or empty when they lie outside the section.
static func _leaf_data(data: PackedByteArray, base: int, at: int) -> PackedByteArray:
	if at < 0 or at + 16 > data.size():
		return PackedByteArray()
	var start: int = _u32(data, at) - base
	var size: int = _u32(data, at + 4)
	if start < 0 or size <= 0 or start + size > data.size():
		return PackedByteArray()
	return data.slice(start, start + size)


static func _le32(value: int) -> PackedByteArray:
	return PackedByteArray([value & 255, (value >> 8) & 255, (value >> 16) & 255, (value >> 24) & 255])


static func _u16(bytes: PackedByteArray, at: int) -> int:
	if at < 0 or at + 2 > bytes.size():
		return 0
	return bytes[at] | (bytes[at + 1] << 8)


static func _u32(bytes: PackedByteArray, at: int) -> int:
	if at < 0 or at + 4 > bytes.size():
		return 0
	return bytes[at] | (bytes[at + 1] << 8) | (bytes[at + 2] << 16) | (bytes[at + 3] << 24)

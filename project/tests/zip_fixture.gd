class_name ZipFixture
extends RefCounted
## Test helper: writes small zips byte by byte (stored entries), so a test can set the file mode, the flags and the
## declared sizes that Godot's own ZIPPacker never lets it set (symlink entries, encrypted entries, lying sizes).

static var _table: PackedInt64Array = PackedInt64Array()


## entries: Array of {"name": String, "data": String (default ""), "mode": int (unix mode, default 0), "flags": int,
## "declared": int (declared size, default the real one), "declared_compressed": int (declared compressed size, default
## the real one), "raw_name": PackedByteArray (the file name bytes, for names GDScript strings cannot hold)}.
## A name ending in "/" is a folder entry.
static func write(path: String, entries: Array[Dictionary]) -> void:
	var body: PackedByteArray = PackedByteArray()
	var central: PackedByteArray = PackedByteArray()
	for entry: Dictionary in entries:
		var name: PackedByteArray = entry["raw_name"] if entry.has("raw_name") else str(entry["name"]).to_utf8_buffer()
		var data: PackedByteArray = str(entry.get("data", "")).to_utf8_buffer()
		var declared: int = UpdateData.integer(entry.get("declared", data.size()))
		var declared_packed: int = UpdateData.integer(entry.get("declared_compressed", data.size()))
		var flags: int = UpdateData.integer(entry.get("flags", 0)) | 0x800
		var crc: int = _crc32(data)
		var offset: int = body.size()
		_u32(body, 0x04034b50)
		_u16(body, 20)
		_u16(body, flags)
		_u16(body, 0)
		_u32(body, 0)
		_u32(body, crc)
		_u32(body, data.size())
		_u32(body, data.size())
		_u16(body, name.size())
		_u16(body, 0)
		body.append_array(name)
		body.append_array(data)
		var mode: int = UpdateData.integer(entry.get("mode", 0))
		_u32(central, 0x02014b50)
		_u16(central, (3 << 8) | 20)
		_u16(central, 20)
		_u16(central, flags)
		_u16(central, 0)
		_u32(central, 0)
		_u32(central, crc)
		_u32(central, declared_packed)
		_u32(central, declared)
		_u16(central, name.size())
		_u16(central, 0)
		_u16(central, 0)
		_u16(central, 0)
		_u16(central, 0)
		_u32(central, mode << 16)
		_u32(central, offset)
		central.append_array(name)
	var out: PackedByteArray = body.duplicate()
	var central_offset: int = out.size()
	out.append_array(central)
	_u32(out, 0x06054b50)
	_u16(out, 0)
	_u16(out, 0)
	_u16(out, entries.size())
	_u16(out, entries.size())
	_u32(out, central.size())
	_u32(out, central_offset)
	_u16(out, 0)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(out)
	file.close()


static func _u16(into: PackedByteArray, value: int) -> void:
	into.append(value & 0xFF)
	into.append((value >> 8) & 0xFF)


static func _u32(into: PackedByteArray, value: int) -> void:
	_u16(into, value & 0xFFFF)
	_u16(into, (value >> 16) & 0xFFFF)


static func _crc32(data: PackedByteArray) -> int:
	if _table.is_empty():
		_table.resize(256)
		for index: int in 256:
			var value: int = index
			for _bit: int in 8:
				value = (0xEDB88320 ^ (value >> 1)) if value & 1 != 0 else (value >> 1)
			_table[index] = value
	var crc: int = 0xFFFFFFFF
	for byte: int in data:
		crc = _table[(crc ^ byte) & 0xFF] ^ (crc >> 8)
	return crc ^ 0xFFFFFFFF

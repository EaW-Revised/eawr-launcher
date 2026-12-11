class_name AdpcmWav
extends RefCounted
## The system's players do not all open IMA ADPCM WAV files (some game sounds), so their temporary copy is
## converted to 16-bit PCM. Any other file is returned as it is.

const IMA_ADPCM: int = 0x11
const INDEX_STEP: PackedInt32Array = [-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8]
const STEPS: PackedInt32Array = [
	7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107,
	118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876,
	963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358,
	5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086,
	29794, 32767]


static func playable(raw: PackedByteArray) -> PackedByteArray:
	var chunks: Dictionary = _chunks(raw)
	if not chunks.has("fmt ") or not chunks.has("data"):
		return raw
	var format: Vector2i = chunks["fmt "]
	if format.y < 16 or raw.decode_u16(format.x) != IMA_ADPCM:
		return raw
	var channels: int = raw.decode_u16(format.x + 2)
	var rate: int = raw.decode_u32(format.x + 4)
	var block: int = raw.decode_u16(format.x + 12)
	if channels < 1 or channels > 8 or block <= 4 * channels:
		return raw
	var data: Vector2i = chunks["data"]
	var pcm: PackedByteArray = _decode(raw, data, channels, block)
	# "fact" holds the real length; the last block is padded.
	var fact: Vector2i = chunks.get("fact", Vector2i.ZERO)
	if fact.y >= 4:
		var frames: int = raw.decode_u32(fact.x)
		pcm = pcm.slice(0, mini(pcm.size(), frames * channels * 2))
	return _wav(pcm, channels, rate)


## Chunk id -> (offset, size) of a RIFF WAVE file; empty when it is none.
static func _chunks(raw: PackedByteArray) -> Dictionary:
	var out: Dictionary = {}
	if raw.size() < 12 or raw.slice(0, 4).get_string_from_ascii() != "RIFF" or raw.slice(8, 12).get_string_from_ascii() != "WAVE":
		return out
	var at: int = 12
	while at + 8 <= raw.size():
		var size: int = raw.decode_u32(at + 4)
		out[raw.slice(at, at + 4).get_string_from_ascii()] = Vector2i(at + 8, mini(size, raw.size() - at - 8))
		at += 8 + size + (size & 1)
	return out


static func _decode(raw: PackedByteArray, data: Vector2i, channels: int, block: int) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	var start: int = data.x
	var end: int = data.x + data.y
	while start + 4 * channels <= end:
		var size: int = mini(block, end - start)
		# Eight samples per channel in every following group of four bytes.
		var groups: int = (size - 4 * channels) / (4 * channels)
		var frames: int = 1 + groups * 8
		var base: int = out.size()
		out.resize(base + frames * channels * 2)
		for channel: int in channels:
			var head: int = start + 4 * channel
			var sample: int = raw.decode_s16(head)
			var index: int = clampi(raw[head + 2], 0, 88)
			out.encode_s16(base + channel * 2, sample)
			for group: int in groups:
				var from: int = start + 4 * channels + group * 4 * channels + 4 * channel
				for n: int in 8:
					var nibble: int = (raw[from + n / 2] >> (4 * (n & 1))) & 0xF
					var step: int = STEPS[index]
					var difference: int = step >> 3
					if nibble & 4:
						difference += step
					if nibble & 2:
						difference += step >> 1
					if nibble & 1:
						difference += step >> 2
					sample = clampi(sample - difference if nibble & 8 else sample + difference, -32768, 32767)
					index = clampi(index + INDEX_STEP[nibble], 0, 88)
					out.encode_s16(base + ((1 + group * 8 + n) * channels + channel) * 2, sample)
		start += size
	return out


static func _wav(pcm: PackedByteArray, channels: int, rate: int) -> PackedByteArray:
	var head: PackedByteArray = PackedByteArray()
	head.resize(44)
	var texts: Array = [[0, "RIFF"], [8, "WAVE"], [12, "fmt "], [36, "data"]]
	for text: Array in texts:
		var bytes: PackedByteArray = str(text[1]).to_ascii_buffer()
		for index: int in 4:
			var at: int = text[0]
			head[at + index] = bytes[index]
	head.encode_u32(4, 36 + pcm.size())
	head.encode_u32(16, 16)
	head.encode_u16(20, 1)
	head.encode_u16(22, channels)
	head.encode_u32(24, rate)
	head.encode_u32(28, rate * channels * 2)
	head.encode_u16(32, channels * 2)
	head.encode_u16(34, 16)
	head.encode_u32(40, pcm.size())
	head.append_array(pcm)
	return head

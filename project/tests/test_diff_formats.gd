extends TestCase
## game#10301: .dat rows and the PCM copy of an IMA ADPCM sound (synthetic bytes, no game data).


func test_string_tables_show_added_removed_and_changed_keys_sorted() -> void:
	var result: Dictionary = StringsDiff.compare([["B", "old"], ["A", "same"], ["C", "gone"]], [["D", "new\ntext"], ["B", "now"], ["A", "same"]])
	check_equal([result["added"], result["removed"], result["changed"]], [1, 1, 1], "counts")
	check_equal(result["rows"], [["B", "old", "now"], ["C", "gone", null], ["D", null, "new\ntext"]], "rows")
	check_equal(StringsDiff.line("D", "new\ntext"), "D = new\\ntext", "one line")
	check_equal(StringsDiff.line("C", null), "", "no key on this side")


func _wav(format: int, fact: int, data: PackedByteArray) -> PackedByteArray:
	var fmt: PackedByteArray = PackedByteArray()
	fmt.resize(20)
	fmt.encode_u16(0, format)
	fmt.encode_u16(2, 1)
	fmt.encode_u32(4, 22050)
	fmt.encode_u16(12, 8)
	fmt.encode_u16(14, 4)
	var length: PackedByteArray = PackedByteArray()
	length.resize(4)
	length.encode_u32(0, fact)
	var body: PackedByteArray = "WAVE".to_ascii_buffer()
	for chunk: Array in [["fmt ", fmt], ["fact", length], ["data", data]]:
		var bytes: PackedByteArray = chunk[1]
		var size: PackedByteArray = PackedByteArray()
		size.resize(4)
		size.encode_u32(0, bytes.size())
		body.append_array(str(chunk[0]).to_ascii_buffer())
		body.append_array(size)
		body.append_array(bytes)
	var out: PackedByteArray = "RIFF".to_ascii_buffer()
	var total: PackedByteArray = PackedByteArray()
	total.resize(4)
	total.encode_u32(0, body.size())
	out.append_array(total)
	out.append_array(body)
	return out


func test_ima_adpcm_becomes_pcm() -> void:
	# One block: predictor 0, step index 0, then the nibbles 7, F, 0, 0, 0, 0, 0, 0.
	var out: PackedByteArray = AdpcmWav.playable(_wav(0x11, 3, PackedByteArray([0, 0, 0, 0, 0xF7, 0, 0, 0])))
	check_equal(out.decode_u16(20), 1, "PCM")
	check_equal(out.decode_u32(24), 22050, "rate")
	check_equal(out.decode_u16(34), 16, "bits")
	check_equal(out.decode_u32(40), 6, "cut to the fact length")
	check_equal([out.decode_s16(44), out.decode_s16(46), out.decode_s16(48)], [0, 11, -19], "samples")


func test_other_sounds_are_left_alone() -> void:
	var pcm: PackedByteArray = _wav(1, 2, PackedByteArray([1, 0, 2, 0]))
	check_equal(AdpcmWav.playable(pcm), pcm, "PCM")
	var mp3: PackedByteArray = PackedByteArray([0xFF, 0xFB, 0x90, 0x00])
	check_equal(AdpcmWav.playable(mp3), mp3, "MP3")

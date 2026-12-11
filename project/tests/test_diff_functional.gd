extends TestCase
## game#10301: the diff window counts only changes that matter. The cases are those of the approved mock.


## (lines added, lines removed)
func _counts(left: String, right: String, path: String, comments: bool = false) -> Vector2i:
	var result: Dictionary = FunctionalDiff.compare(TextDecode.decode(left.to_utf8_buffer()), TextDecode.decode(right.to_utf8_buffer()), path, comments)
	return _lines(result)


func _lines(result: Dictionary) -> Vector2i:
	var plus: int = result["plus"]
	var minus: int = result["minus"]
	return Vector2i(plus, minus)


func test_lua_layout_line_ends_and_comments_do_not_count() -> void:
	check_equal(_counts("if a then\n  b = 1\nend\n", "if a then b=1 end\r\n\r\n", "x.lua"), Vector2i.ZERO, "reflowed")
	check_equal(_counts("a = 1 -- old\n", "a = 1 -- new\n--[[ more ]]\n", "x.lua"), Vector2i.ZERO, "comments only")
	check_equal(_counts("a = 1 -- old\n", "a = 1 -- new\n", "x.lua", true), Vector2i(1, 1), "comments asked for")
	check_equal(_counts("--[==[ a\nb ]==]\nc = 1\n", "c = 1\n", "x.lua"), Vector2i.ZERO, "long comment")


func test_lua_spacing_inside_strings_counts() -> void:
	check_equal(_counts("a = \"x y\"\n", "a = \"x  y\"\n", "x.lua"), Vector2i(1, 1), "string")
	check_equal(_counts("a = \"-- no comment\"\n", "a = \"-- other\"\n", "x.lua"), Vector2i(1, 1), "dashes in a string")
	check_equal(_counts("a = [[x y]]\n", "a = [[x  y]]\n", "x.lua"), Vector2i(1, 1), "long string")


func test_xml_tag_layout_does_not_count_but_values_do() -> void:
	var left: String = "<A Name=\"n x\">\n  <B> 1, 2 </B>\n</A>"
	var right: String = "<A\n   Name = \"n x\" ><B>1, 2</B></A>\n<!-- c -->"
	check_equal(_counts(left, right, "x.xml"), Vector2i.ZERO, "attribute layout, indentation, a comment")
	check_equal(_counts("<A Name=\"n x\"/>", "<A Name=\"n  x\"/>", "x.xml"), Vector2i(1, 1), "attribute value")
	check_equal(_counts("<B>1, 2</B>", "<B>1,  2</B>", "x.xml"), Vector2i(1, 1), "element text")
	check_equal(_counts("<!-- a > b -->\n<B>1</B>", "<B>1</B>", "x.XML"), Vector2i.ZERO, "a > inside a comment")


func test_other_text_counts_by_line() -> void:
	check_equal(_counts("a   b\n\nc\n", "a b\r\nc\r\n", "x.rc"), Vector2i.ZERO, "spacing and blank lines")
	check_equal(_counts("a\nb\nc\n", "a\nc\nd\n", "x.txt"), Vector2i(1, 1), "one removed, one added")


func test_same_ignores_the_byte_order_mark_and_line_ends() -> void:
	var left: PackedByteArray = PackedByteArray([0xEF, 0xBB, 0xBF])
	left.append_array("a = 1\r\n".to_utf8_buffer())
	check(FunctionalDiff.same(left, "a=1\n".to_utf8_buffer(), "x.lua"), "BOM and CRLF")
	check(not FunctionalDiff.same("a = 1".to_utf8_buffer(), "a = 2".to_utf8_buffer(), "x.lua"), "another value")


func test_rows_put_unchanged_lines_beside_each_other() -> void:
	var result: Dictionary = FunctionalDiff.compare("a = 1\nb = 2\nc = 3\n", "a = 1\nnew = 0\nb = 9\nc = 3\n", "x.lua", false)
	check_equal(result["rows"], [[0, 0, false, false], [1, 1, true, true], [-1, 2, false, true], [2, 3, false, false]], "rows")
	check_equal(result["changes"], PackedInt32Array([1]), "one change")


func test_a_large_file_with_a_few_changes() -> void:
	var lines: PackedStringArray = PackedStringArray()
	for index: int in 20000:
		lines.append("\t<Unit Name=\"u%d\"><Max_Speed>%d</Max_Speed></Unit>" % [index, index % 7])
	var left: String = "<Units>\n" + "\n".join(lines) + "\n</Units>\n"
	lines[10] = "<Unit Name=\"u10\"><Max_Speed>99</Max_Speed></Unit>"
	lines.remove_at(15000)
	var right: String = "<Units>\n" + "\n".join(lines) + "\n</Units>\n"
	var started: int = Time.get_ticks_msec()
	var result: Dictionary = FunctionalDiff.compare(left, right, "x.xml", false)
	check_equal(_lines(result), Vector2i(1, 2), "counts")
	check(Time.get_ticks_msec() - started < 15000, "the comparison takes seconds, not minutes")


func test_decoding_and_text_sniffing() -> void:
	check_equal(TextDecode.decode(PackedByteArray([0xFF, 0xFE, 0x61, 0x00, 0x62, 0x00])), "ab", "UTF-16")
	check_equal(TextDecode.decode(PackedByteArray([0x61, 0xE9])), "a" + String.chr(0xE9), "Latin-1 when not UTF-8")
	check(TextDecode.is_text("x.bin", "plain words".to_utf8_buffer()), "text by content")
	check(not TextDecode.is_text("x.bin", PackedByteArray([1, 0, 2])), "a NUL byte is binary")
	check(not TextDecode.is_text("x.dds", PackedByteArray([0x44, 0x44, 0x53, 0xFF, 0xFE, 0x80])), "invalid UTF-8 is binary")
	var long: PackedByteArray = "a".repeat(1023).to_utf8_buffer()
	long.append_array(String.chr(0xE9).to_utf8_buffer())
	check(TextDecode.is_text("x.bin", long), "a character split at the sniff limit")


func test_repeated_lines_still_count_only_what_was_added() -> void:
	var lines: String = "alpha\nbeta\n".repeat(100)
	check_equal(_counts(lines, "first\n" + lines + "last\n", "x.txt"), Vector2i(2, 0), "two lines among 200 repeats")


func test_a_nul_byte_and_cdata_spaces_are_not_ignored() -> void:
	var left: PackedByteArray = "a = 1\n".to_utf8_buffer()
	left.append(0)
	var right: PackedByteArray = left.duplicate()
	left.append_array("b = 1".to_utf8_buffer())
	right.append_array("b = 2".to_utf8_buffer())
	check(not FunctionalDiff.same(left, right, "x.lua"), "a change after a NUL byte")
	check_equal(_counts("<a><![CDATA[x  y]]></a>", "<a><![CDATA[x y]]></a>", "x.xml"), Vector2i(1, 1), "CDATA")

extends TestCase
## The Workshop items to fetch: pasted links and numbers, and the subscribed ones in Steam's list file.

const ACCOUNT: String = "76500000001"
const LIST: String = """"AppWorkshop"
{
	"appid"		"32470"
	"WorkshopItemsInstalled"
	{
		"1001"
		{
			"size"		"5"
		}
	}
	"WorkshopItemDetails"
	{
		"1001"
		{
			"manifest"		"77"
			"subscribedby"		"%s"
		}
		"1002"
		{
			"manifest"		"78"
		}
		"1003"
		{
			"subscribedby"		"0"
		}
		"1004"
		{
			"subscribedby"		"%s"
		}
	}
}
""" % [ACCOUNT, ACCOUNT]


func _file(text: String) -> String:
	var path: String = "user://" + SteamItemList.FILE_NAME
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	return path


func test_pasted_links_and_numbers() -> void:
	check_equal(SteamItemList.from_text("https://steamcommunity.com/sharedfiles/filedetails/?id=1125571106, 2046607781;\n 1125571106 https://steamcommunity.com/workshop/filedetails/?id=7&searchtext=x"),
		PackedStringArray(["1125571106", "2046607781", "7"]), "each once, in order")
	check_equal(SteamItemList.from_text("https://example.com/?id=5 0 abc 12x -3 123456789012345678901").size(), 0, "nothing else counts")
	check_equal(SteamItemList.from_text("").size(), 0, "empty")


func test_only_subscribed_items_of_this_game() -> void:
	check_equal(SteamItemList.subscribed(_file(LIST)), PackedStringArray(["1001", "1004"]), "the marked ones")
	check_equal(SteamItemList.subscribed(_file(LIST.replace("\"32470\"", "\"440\""))).size(), 0, "another game's list")
	check_equal(SteamItemList.subscribed("user://no-such-file.acf").size(), 0, "no file")


func test_damaged_lists_give_nothing() -> void:
	for text: String in ["", "{", "}", "\"a\"", "\"a\" { \"b\"", "\"a\" { \"b\" }", "\"a\" \"b\" }", "\"a\" {".repeat(50)]:
		check_equal(SteamItemList.parse(text), {}, text.left(20).c_escape())
	check_equal(SteamItemList.subscribed(_file(LIST.left(LIST.length() - 6))).size(), 0, "a file that was cut off")
	check_equal(SteamItemList.parse("\"a\" { \"b\" \"c \\\" d\" }"), {"a": {"b": "c \\\" d"}}, "a quote inside a value")

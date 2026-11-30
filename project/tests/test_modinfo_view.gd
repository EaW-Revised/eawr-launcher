extends IconTestCase
## What the launcher shows of a mod's eaw.modinfo (#8962 version, #8963 summary and icon).


func _info(modinfo: Variant) -> Dictionary:
	return {"key": "mods:Demo", "metadata": {"modinfo": modinfo}}


func test_version_comes_from_metadata_modinfo() -> void:
	check_equal(ModinfoView.version(_info({"version": "1.5.5"})), "1.5.5", "version read from metadata.modinfo")
	check_equal(ModinfoView.version(_info({"version": "3.3"})), "3.3", "a two-part version is kept as text")
	check_equal(ModinfoView.version(_info({"version": 4})), "4", "a number is shown as text")
	check_equal(ModinfoView.version(_info({"version": ["x"]})), "", "a wrong-typed version shows nothing")
	check_equal(ModinfoView.version({"key": "mods:Demo"}), "", "no modinfo shows nothing")
	check_equal(ModinfoView.version({"key": "mods:Demo", "metadata": {}}), "", "metadata without modinfo shows nothing")
	check_equal(ModinfoView.version({"key": "mods:Demo", "metadata": "oops"}), "", "metadata of the wrong type shows nothing")
	check_equal(ModinfoView.version({"key": "builtin:revised", "version": "0.3.2"}), "0.3.2", "the built-in layer keeps its own version")


func test_bbcode_is_stripped_and_link_text_kept() -> void:
	check_equal(ModinfoView.plain("[b]Bold[/b] and [i]italic[/i]"), "Bold and italic", "style tags dropped")
	check_equal(ModinfoView.plain("See [url=https://example.com/a?b=1]the site[/url] now"), "See the site now", "link text kept, address dropped")
	check_equal(ModinfoView.plain("[h1]Title[/h1]\nBody"), "Title\nBody", "heading tag dropped")
	check_equal(ModinfoView.plain("[list][*]One[*]Two[/list]"), "\u2022 One\u2022 Two", "list items marked")
	check_equal(ModinfoView.plain("[list]\n[*]One\n[*]Two\n[/list]"), "\u2022 One\n\u2022 Two", "list items on their own lines")
	check_equal(ModinfoView.plain("Look [img]https://example.com/x.png[/img] here"), "Look https://example.com/x.png here", "image tags dropped")
	check_equal(ModinfoView.plain("[B]Upper[/B] [COLOR=red]red[/COLOR]"), "Upper red", "tags are case-insensitive, with values")
	check_equal(ModinfoView.plain("a < b [not a tag] [1]"), "a < b [not a tag] [1]", "other brackets stay")
	check_equal(ModinfoView.plain("one\r\n\r\n\r\n\r\ntwo"), "one\n\ntwo", "blank runs collapse")
	check_equal(ModinfoView.plain(""), "", "empty stays empty")


func test_summary_is_capped_and_wrong_types_show_nothing() -> void:
	var long: String = "word ".repeat(400)
	var shown: String = ModinfoView.summary(_info({"summary": long}))
	check(shown.length() <= ModinfoView.SUMMARY_LIMIT + 1, "summary cut to a sane length")
	check(shown.ends_with("\u2026"), "a cut summary says so")
	check_equal(ModinfoView.summary(_info({"summary": "Short [b]one[/b]"})), "Short one", "summary read from metadata.modinfo")
	check_equal(ModinfoView.summary(_info({"summary": 5})), "", "a number is not a summary")
	check_equal(ModinfoView.summary({"key": "mods:Demo"}), "", "no modinfo shows nothing")


func test_icon_path_escape_is_refused_and_missing_icon_shows_nothing() -> void:
	var root: String = _folder("modinfo-icon")
	var outside: String = BASE.path_join("modinfo-icon-outside.png")
	_write(outside, _png(8, Color.RED))
	_write(root.path_join("inside.png"), _png(8, Color.GREEN))
	check_equal(ModinfoView.icon(_info({"icon": "inside.png"})), "inside.png", "icon read from metadata.modinfo")
	check_equal(ModIconFiles.candidates(root, ModinfoView.icon(_info({"icon": "inside.png"})), false), PackedStringArray([root.path_join("inside.png")]), "an icon inside the mod folder is used")
	for bad: String in ["../modinfo-icon-outside.png", "Data/../../modinfo-icon-outside.png", ProjectSettings.globalize_path(outside), "/modinfo-icon-outside.png", "Z" + ":/x.png"]:
		check_equal(ModIconFiles.candidates(_folder("modinfo-empty"), ModinfoView.icon(_info({"icon": bad})), false), PackedStringArray(), "escaping icon refused: " + bad)
	check_equal(ModIconFiles.candidates(_folder("modinfo-empty"), ModinfoView.icon(_info({"icon": "missing.png"})), false), PackedStringArray(), "a missing icon file shows nothing")
	check_equal(ModIconFiles.candidates(_folder("modinfo-empty"), ModinfoView.icon({"key": "mods:Demo"}), false), PackedStringArray(), "no modinfo shows no icon")
	check_equal(OrderListRows.icon_name(_info({"icon": "inside.png"})), "inside.png", "the list reads the same icon")
	DirAccess.remove_absolute(outside)
	_wipe(root)
	_wipe(BASE.path_join("modinfo-empty"))


func test_version_column_and_details_show_modinfo() -> void:
	var model: ManagerModel = _open([], true)
	var screen: ManagerScreen = _screen(model)
	var editor: LoadOrderEditor = screen.get_node("%LoadOrder") as LoadOrderEditor
	var key: String = str(model.records[0].get("key", ""))
	model.records[0].erase("version")
	model.records[0]["metadata"] = {"modinfo": {"version": "1.5.5", "summary": "[b]Big[/b] mod", "icon": "icon.png", "languages": ["en"]}}
	editor.add_layer(model.records[0])
	editor.render()
	var row: TreeItem = editor._tree.get_root().get_first_child()
	check_equal(row.get_text(4), "1.5.5", "Version column filled from metadata.modinfo.version")
	editor._selected = ManagerState.rows(editor.draft.get("layers")).size() - 1
	editor.extras.show_details()
	var text: String = editor.extras.details.text
	check_contains(text, "Version: 1.5.5", "details show the version")
	check_contains(text, "Summary:\nBig mod", "details show the plain summary")
	check(not text.contains("[b]"), "no BBCode in the details")
	model.records[0]["metadata"] = {}
	editor.render()
	row = editor._tree.get_root().get_first_child()
	check_equal(row.get_text(4), "", "absent modinfo leaves the Version column empty")
	editor.extras.show_details()
	check(not editor.extras.details.text.contains("Summary"), "absent modinfo shows no summary")
	check(not editor.extras.details.text.contains("Version:"), "absent modinfo shows no version line")
	check_equal(key, str(model.records[0].get("key", "")), "fixture unchanged")
	screen.free()
	_finish(model)

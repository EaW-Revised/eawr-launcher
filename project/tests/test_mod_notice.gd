extends TestCase
## Issue 118: the one-time "Mods run on a new engine" notice before the first launch with mods.

const MODDED: Dictionary = {"id": "p-modded", "layers": [{"key": "mods:Leaf", "root": "synthetic-mod"}]}
const ROOT: String = "synthetic-game-root"

var _host: Node = null
var _launches: Array[Array] = []
var _opened: PackedStringArray = PackedStringArray()


func _settings_path() -> String:
	return "user://test-mod-notice-%s.json" % Crypto.new().generate_random_bytes(6).hex_encode()


func _notice(path: String) -> ModNotice:
	_host = Node.new()
	(Engine.get_main_loop() as SceneTree).root.get_child(0).add_child(_host)
	var notice: ModNotice = ModNotice.new()
	_host.add_child(notice)
	notice.setup(LayerNames.new(path), func(profile: Dictionary, game_root: String) -> void: _launches.append([profile, game_root]))
	notice.shell_open = func(url: String) -> Error:
		_opened.append(url)
		return OK
	return notice


func _done(path: String) -> void:
	_host.free()
	DirAccess.remove_absolute(path)


func test_a_first_modded_launch_shows_the_notice_and_waits() -> void:
	var path: String = _settings_path()
	var notice: ModNotice = _notice(path)
	check(notice.hold(MODDED, ROOT), "a first launch with a mod is held")
	check(notice.visible, "the notice is shown")
	check_equal(_launches.size(), 0, "nothing launches before the player answers")
	check_equal((notice.find_child("Heading", true, false) as Label).text, "Mods run on a new engine", "heading")
	check_contains((notice.find_child("Body", true, false) as Label).text, "most likely our bug, not the mod's", "body")
	check_equal(notice.get_ok_button().text, "I understand", "confirm button")
	check_equal(notice.get_cancel_button().text, "Cancel", "cancel button")
	check(notice.borderless, "v7 dialog: bold heading, no title bar")
	check(DimOverlay.dims(notice), "the window dims behind it, as behind the other v7 dialogs")
	_done(path)


func test_cancel_escape_and_close_launch_nothing_and_store_nothing() -> void:
	var path: String = _settings_path()
	var notice: ModNotice = _notice(path)
	var cancels: Array[int] = [0]
	notice.canceled.connect(func() -> void: cancels[0] += 1)
	notice.hold(MODDED, ROOT)
	notice.get_cancel_button().pressed.emit()
	check_equal(cancels[0], 1, "Cancel cancels the notice (AcceptDialog hides it)")
	notice.hide()
	check_equal(_launches.size(), 0, "Cancel launches nothing")
	check(not LayerNames.new(path).mod_notice_seen(), "Cancel stores nothing")
	check(notice.dialog_close_on_escape, "Escape closes the notice (AcceptDialog sends canceled)")
	notice.hold(MODDED, ROOT)
	notice.canceled.emit()  # what Escape and closing the dialog send
	notice.hide()
	check_equal(_launches.size(), 0, "Escape / close launches nothing")
	check(not LayerNames.new(path).mod_notice_seen(), "Escape / close stores nothing")
	notice.confirmed.emit()
	check_equal(_launches.size(), 0, "a stray confirm after a cancel launches nothing (the held launch was dropped)")
	_done(path)


func test_i_understand_launches_and_stores_the_flag_then_no_second_notice() -> void:
	var path: String = _settings_path()
	var notice: ModNotice = _notice(path)
	notice.hold(MODDED, ROOT)
	notice.get_ok_button().pressed.emit()
	check_equal(_launches.size(), 1, "I understand launches once")
	if _launches.size() == 1:
		check_equal(_launches[0][0], MODDED, "the held profile is launched")
		check_equal(_launches[0][1], ROOT, "with the held game root")
	check(LayerNames.new(path).mod_notice_seen(), "the acknowledgement is stored in the user profile's settings")
	check(not notice.hold(MODDED, ROOT), "a second modded launch shows no notice")
	check(not notice.visible, "and the dialog stays closed")
	var restarted: ModNotice = ModNotice.install(_host, LayerNames.new(path), func(profile: Dictionary, game_root: String) -> void: _launches.append([profile, game_root]))
	check(not restarted.hold(MODDED, ROOT), "nor after a restart: the flag is read back from the settings file")
	_done(path)


func test_a_base_only_launch_never_shows_the_notice() -> void:
	var path: String = _settings_path()
	var notice: ModNotice = _notice(path)
	check(not notice.hold({"id": "base", "layers": []}, ROOT), "no layers: base game only")
	check(not notice.hold({"id": "probe", "launch": {"frame_rate_limit": 60}}, ROOT), "a profile without a layer list")
	check(not notice.hold({"id": "revised", "layers": [{"key": "builtin:revised"}]}, ROOT), "the built-in Revised layer is a base item")
	check(not notice.hold({"id": "off", "layers": [{"key": "mods:Leaf", "enabled": false}]}, ROOT), "a switched-off mod is not loaded")
	check(not notice.visible, "never shown")
	check(not LayerNames.new(path).mod_notice_seen(), "and nothing stored")
	_done(path)


func test_a_new_user_profile_shows_the_notice_again() -> void:
	var path: String = _settings_path()
	var notice: ModNotice = _notice(path)
	notice.hold(MODDED, ROOT)
	notice.get_ok_button().pressed.emit()
	_done(path)
	var fresh: String = _settings_path()
	var again: ModNotice = _notice(fresh)
	check(again.hold(MODDED, ROOT), "a new profile (fresh launcher settings) asks again")
	_done(fresh)


func test_the_link_opens_the_issues_page_through_the_stub() -> void:
	var path: String = _settings_path()
	var notice: ModNotice = _notice(path)
	notice.hold(MODDED, ROOT)
	check_equal(notice.link.text, "Report a problem to EAWR", "link text")
	check_equal(notice.link.uri, "", "the link never opens a browser by itself (tests stub the opener)")
	check_equal(notice.link.tooltip_text, "Opens GitHub in your browser", "tooltip")
	notice.link.pressed.emit()
	check_equal(_opened, PackedStringArray([EawrLinks.ISSUES_URL]), "opens the public issues page")
	check(notice.visible, "following the link keeps the notice open")
	check_equal(_launches.size(), 0, "and launches nothing")
	_done(path)


## PLAY, Play another instance and a collection's profile all reach the game through main's _play (the model's
## play_requested); the notice is asked there before either launch call, and I understand calls _play again.
func test_every_launch_path_goes_through_the_notice() -> void:
	var source: String = FileAccess.get_file_as_string("res://src/main.gd")
	var start: int = source.find("func _play(")
	var end: int = source.find("\nfunc ", start + 1)
	var body: String = source.substr(start, end - start)
	var hold: int = body.find("_mod_notice.hold(profile, game_root): return")
	check(hold > 0, "_play asks the notice")
	check(body.find("_model.refuse_download()") < hold, "after the missing-mod / download refusal (#73)")
	check(hold < body.find("_play_extra("), "before Play another instance")
	check(hold < body.find("_launcher.play("), "before PLAY")
	check_contains(source, "ModNotice.install(self, _model.names, _play)", "I understand goes back through _play")
	check_contains(source, "_model.play_requested.connect(_play)", "PLAY / collection profiles reach _play")
	check_equal(source.count("_launcher.play(") + source.count("_launcher.play_instance("), 2, "no other launch call in main")


## #73 + #118 order: a profile with an enabled missing mod is refused first; the notice never shows and nothing is
## stored, so the player sees the disclaimer only once Play can really start.
func test_a_missing_mod_is_refused_before_the_notice() -> void:
	var path: String = _settings_path()
	var notice: ModNotice = _notice(path)
	var names: LayerNames = LayerNames.new(path)
	var model: ManagerModel = ManagerModel.new(ModsServiceClient.new(1), names)
	var gone: Dictionary = {"id": "gone", "layers": [{"key": "mods:GONE", "root": "synthetic-gone"}]}
	model.selected = gone
	model.records = [{"key": "mods:GONE", "state": "missing"}]
	var main: Control = (load("res://src/main.gd") as GDScript).new()
	main.set("_model", model)
	main.set("_mod_notice", notice)
	main.call("_play", gone, ROOT)
	check_contains(model.banner, "is not installed", "the missing-mod refusal comes first")
	check(not notice.visible, "the notice is not shown for a refused launch")
	check(not names.mod_notice_seen(), "and nothing is stored")
	check_equal(_launches.size(), 0, "nothing launches")
	main.free()
	_done(path)

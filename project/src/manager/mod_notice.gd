class_name ModNotice
extends ConfirmationDialog
## The one-time notice before the first launch with mods (issue 118): problems in a mod are most likely EAWR's bugs,
## so players report them to EAWR, not to the mod's authors. Every launch path (PLAY, Play another instance, a
## collection's profile) reaches the game through main's _play, which asks hold() first.
## I understand stores the acknowledgement in this user profile's launcher settings and launches; Cancel, Escape or
## closing launches nothing and stores nothing. A load order with only the base items never shows it.

const HEADING: String = "Mods run on a new engine"
const BODY: String = "EAWR is a new engine. If something looks wrong in a mod, it is most likely our bug, not the mod's. Please report it to EAWR, not to the mod's authors."
const LINK_TEXT: String = "Report a problem to EAWR"
const WIDTH: int = 490

## Opens a URL in the system browser; tests replace it.
var shell_open: Callable = OS.shell_open
var link: LinkButton = LinkButton.new()
var _names: LayerNames = null
var _launch: Callable = Callable()
var _profile: Dictionary = {}
var _game_root: String = ""
## Set on I understand, so a settings file that cannot be written does not ask again in this session.
var _acknowledged: bool = false


## Adds the notice under `host` (the main window). `launch` is called with (profile, game_root) once the player confirms.
static func install(host: Node, names: LayerNames, launch: Callable) -> ModNotice:
	var notice: ModNotice = ModNotice.new()
	notice.name = "ModNotice"
	host.add_child(notice)
	notice.setup(names, launch)
	return notice


func setup(names: LayerNames, launch: Callable) -> void:
	_names = names
	_launch = launch
	title = HEADING
	# v7 dialog (as About and the zip clash dialog): no title bar above the bold heading, buttons grouped right.
	borderless = true
	var content: VBoxContainer = VBoxContainer.new()
	content.name = "Content"
	content.custom_minimum_size = Vector2(WIDTH, 0)
	content.add_theme_constant_override("separation", 10)
	var heading: Label = Label.new()
	heading.name = "Heading"
	heading.text = HEADING
	heading.add_theme_font_override("font", heading.get_theme_font("bold_font", "RichTextLabel"))
	heading.add_theme_font_size_override("font_size", 18)
	content.add_child(heading)
	var body: Label = Label.new()
	body.name = "Body"
	body.text = BODY
	body.custom_minimum_size = Vector2(WIDTH, 0)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(body)
	link.name = "ReportLink"
	link.text = LINK_TEXT
	link.uri = ""  # opened through shell_open, so tests never start a browser
	link.tooltip_text = EawrLinks.TOOLTIP
	link.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	ZipImportController.style_link(link)
	link.pressed.connect(func() -> void: shell_open.call(EawrLinks.ISSUES_URL))
	content.add_child(link)
	add_child(content)
	ok_button_text = "I understand"
	cancel_button_text = "Cancel"
	DialogButtons.group_right(self)
	confirmed.connect(_on_confirmed)
	canceled.connect(_clear)


## True when the load order has a mod beyond the base items (Revised, Forces of Corruption, Empire at War).
static func has_mods(profile: Dictionary) -> bool:
	for layer: Dictionary in ManagerState.rows(profile.get("layers")):
		if layer.get("enabled", true) != false and not str(layer.get("key", "")).begins_with("builtin:"):
			return true
	return false


## True when the notice is shown for this launch (the caller stops; I understand launches later).
func hold(profile: Dictionary, game_root: String) -> bool:
	if _names == null or _acknowledged or not has_mods(profile) or _names.mod_notice_seen():
		return false
	_profile = profile.duplicate(true)
	_game_root = game_root
	popup_centered()
	DialogCentre.keep_centred(self)
	return true


func _on_confirmed() -> void:
	var profile: Dictionary = _profile
	var game_root: String = _game_root
	_clear()
	if profile.is_empty():
		return
	# A settings file that cannot be written only means the notice shows again next session; the launch goes ahead.
	_acknowledged = true
	_names.mark_mod_notice_seen()
	if _launch.is_valid():
		_launch.call(profile, game_root)


func _clear() -> void:
	_profile = {}
	_game_root = ""

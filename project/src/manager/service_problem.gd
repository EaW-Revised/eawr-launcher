class_name ServiceProblem
extends RefCounted
## The red bar for a mods service that cannot be used: the cause and one next step per error code, with the code
## in small text beside it, "Try again" (restarts the service in this window) and "Open log folder".

const MISSING: String = "The mods service file is missing or blocked. Re-download the latest release into a new, empty folder. If your antivirus removed a file, restore or allow it."
const STOPPED: String = "The mods service stopped. Start the launcher again. If it happens again, send us the log."
const TIMEOUT: String = "The mods service did not answer in time. Click Try again."
const MISMATCH: String = "The launcher and the mods service do not match. Update the launcher and the game to the same release."
const OTHER: String = "The mods service could not be used. Click Try again. If it happens again, send us the log."


static func bar_text(code: String) -> String:
	match code:
		ServiceProtocol.ERR_SERVICE_NOT_FOUND:
			return MISSING
		ServiceProtocol.ERR_TRANSPORT_CLOSED:
			return STOPPED
		ServiceProtocol.ERR_TIMEOUT:
			return TIMEOUT
		ServiceProtocol.ERR_PROTOCOL_MISMATCH:
			return MISMATCH
	return OTHER


## A mismatch stays one until the files change, so it has no retry.
static func can_retry(code: String) -> bool:
	return code != ServiceProtocol.ERR_PROTOCOL_MISMATCH


## Where the text asks for the log.
static func offers_log(code: String) -> bool:
	var text: String = bar_text(code)
	return text == STOPPED or text == OTHER


## Connects the bar's two buttons.
static func bind(screen: ManagerScreen) -> void:
	(screen.get_node("%RetryService") as Button).pressed.connect(func() -> void: screen.model.retry_service())
	(screen.get_node("%OpenLogFolder") as Button).pressed.connect(func() -> void:
		var opener: ExternalOpen = ExternalOpen.new()
		opener.shell_open = screen.shell_open
		var folder: String = screen.model.service_log.get_base_dir()
		if not opener.open_folder(folder):
			(screen.get_node("%BannerCode") as Label).text = "The folder could not be opened: " + folder)


## Shows the code and the buttons only while the bar shows the service problem itself.
static func render(model: ManagerModel, banner: Label) -> void:
	var shown: bool = not model.service_code.is_empty() and model.problem == bar_text(model.service_code) \
		and ManagerBanner.is_problem(model, banner.text)
	var code: Label = banner.get_node_or_null("../BannerCode") as Label
	if code == null: # a bare banner label, without the manager scene's row
		return
	code.visible = shown
	code.text = model.service_code if shown else ""
	(banner.get_node("../RetryService") as Button).visible = shown and can_retry(model.service_code)
	(banner.get_node("../OpenLogFolder") as Button).visible = shown and offers_log(model.service_code)

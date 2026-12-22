class_name UpdatePageFlow
extends RefCounted
## macOS: the launcher finds a new version and opens its download page; the player replaces the app. Nothing is
## downloaded or installed here (docs/design/updater.md, section 16).

const OPEN: String = "Open download page"
const NOTE: String = " - quit EAWR, then replace the app with the new one"
const OPENED: String = "The download page is open in your browser. Quit EAWR, then replace the app with the downloaded one. macOS asks you to allow the new app once."
const NOT_OPENED: String = "The download page could not be opened. It is at %s"


static func page_url(candidate: Dictionary) -> String:
	return EawrLinks.RELEASES_URL + "/tag/" + str(candidate["tag"]).uri_encode()


static func button_text(client: UpdateClient, otherwise: String) -> String:
	return OPEN if client.opens_page else otherwise


static func question(client: UpdateClient, version: String) -> String:
	var ready: String = "Update ready: %s on %s. " % [version, client.settings.channel()]
	return ready + ("Open the download page?" if client.opens_page else "Update now?")


## Opens the page of the panel's candidate. False where the launcher installs updates itself.
static func opened(panel: UpdatesPanel) -> bool:
	if not panel.client.opens_page:
		return false
	var url: String = page_url(panel.client.candidate)
	panel.show_message(OPENED if panel.shell_open.call(url) == OK else NOT_OPENED % url)
	return true

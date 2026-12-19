class_name UpdateNotice
extends RefCounted
## What the startup check tells the player: when a known update forces a check, the notes, and the failure line.

const FAILED_TEXT: String = "Could not check for updates right now."
const MAX_NOTES: int = 2000


## An automatic check waits for the 12 hour spacing, except while a known update is still pending
## (a 304 revalidation of the listing is cheap), so a pending update is never hidden. A preview install on the Stable
## channel also checks every time: the older stable it is offered (launcher#223) is not remembered as pending. The same
## holds for a private kit on Preview (launcher#226).
static func spacing_skips(settings: UpdateSettings, installed: String, manual: bool, stamp: int,
		on_kit: bool = false) -> bool:
	var going_back: bool = UpdateVersion.is_prerelease(installed) and settings.channel() == "stable" \
			or on_kit and settings.channel() == "preview"
	return not manual and not going_back and not settings.check_due(stamp) and not settings.update_pending(installed)


## The manifest's notes, or the release body from the listing when the manifest has none.
static func notes(manifest: Dictionary, candidate: Dictionary) -> String:
	var text: String = str(manifest.get("notes", "")).strip_edges()
	if text.is_empty():
		text = str(candidate.get("notes", "")).strip_edges()
	return text.left(MAX_NOTES)

class_name UpdateGuard
extends RefCounted
## The questions the player must answer before a build changes channel kind or goes backwards. An empty answer
## means "no need to ask"; otherwise the text is shown as the confirmation and the step waits for a yes.


## Before downloading or installing `candidate` (a private kit or a public release).
static func confirm_reason(candidate: Dictionary, installed: String, on_kit: bool) -> String:
	if candidate.is_empty():
		return ""
	var version: String = str(candidate.get("version", ""))
	if UpdateData.flag(candidate.get("private")):
		if UpdateVersion.compare(version, installed) < 0:
			return "This private test kit (%s) is older than the version you have (%s). Installing it goes back to an older build." \
				% [version, installed]
		return ""
	if UpdateDowngrade.is_downgrade(candidate):
		return ("Go back to stable %s? You have preview %s.\n\nSaves made in the preview may not load in stable. " \
			+ "They are kept, not deleted. Your profiles, mods and settings stay too.") % [version, installed]
	if on_kit:
		return "You are using a private test kit. Installing public version %s leaves the private channel and replaces the kit." \
			% version
	return ""


## Before the channel choice moves from Private to Stable or Preview (or the private access is removed).
static func leave_reason(on_kit: bool) -> String:
	if not on_kit:
		return ""
	return "You are using a private test kit. Leaving the private channel stops offering kits; a public build that is " \
		+ "older than the kit is never offered automatically, and installing a public build asks again. Leave the private channel?"

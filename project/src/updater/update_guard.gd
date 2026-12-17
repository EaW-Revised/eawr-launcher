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
	if UpdateDowngrade.is_downgrade(candidate) and UpdateDowngrade.is_from_kit(candidate):
		return ("Leave your private test kit for public version %s?\n\nIts number ranks below the kit's (%s), so it may " \
			+ "be an older build: saves made in the kit may not load in it. They are kept, not deleted. Your profiles, " \
			+ "mods and settings stay too.") % [version, installed]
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
	return "You are using a private test kit. Leaving the private channel stops offering kits; a public build is " \
		+ "never installed without another yes. Leave the private channel?"

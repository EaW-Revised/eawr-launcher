class_name EawrLinks
extends RefCounted
## The public EAWR pages the launcher opens in the system browser. The mod notice's "Report a problem" link and
## the header's Report a bug button (#119, #143) both start from ISSUES_URL (issues #118 and #119), so they cannot drift apart.

const ISSUES_URL: String = "https://github.com/EaW-Revised/EaW-Revised/issues"
const BUG_REPORT_URL: String = ISSUES_URL + "/new?template=bug_report.yml"
const IDEAS_URL: String = "https://github.com/EaW-Revised/EaW-Revised/discussions/categories/ideas"
const DISCORD_URL: String = "https://discord.gg/ZRPvCzazB"
const TOOLTIP: String = "Opens GitHub in your browser"

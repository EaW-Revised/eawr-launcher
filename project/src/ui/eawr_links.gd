class_name EawrLinks
extends RefCounted
## The public pages the launcher opens in the system browser. The mod notice's "Report a problem" link and
## the header's Report a bug button (#119, #143) both start from ISSUES_URL (issues #118 and #119), so they cannot drift apart.

const ISSUES_URL: String = "https://github.com/EaW-Revised/EaW-Revised/issues"
const BUG_REPORT_URL: String = ISSUES_URL + "/new?template=bug_report.yml"
const IDEAS_URL: String = "https://github.com/EaW-Revised/EaW-Revised/discussions/categories/ideas"
const RELEASES_URL: String = "https://github.com/EaW-Revised/EaW-Revised/releases"
const DISCORD_URL: String = "https://discord.gg/ZRPvCzazB"
const TOOLTIP: String = "Opens GitHub in your browser"
## The licence and the source of the FFmpeg libraries in the game's movie decoder, linked from About. The source
## is the version the game pins (third_party/ffmpeg/lock.json in the game repository).
const FFMPEG_LICENCE_URL: String = "https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html"
const FFMPEG_SOURCE_URL: String = "https://ffmpeg.org/releases/ffmpeg-8.1.4.tar.xz"

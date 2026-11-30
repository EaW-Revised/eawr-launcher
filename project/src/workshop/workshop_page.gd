class_name WorkshopPage
extends RefCounted
## The title on an item's public Workshop page, for items the Web API will not describe (result 9: unlisted items
## are reachable by link; private and friends-only ones show an error page with no title). Plain text only: tags
## are dropped, entities decoded, control characters removed, length capped (LayerNames._clean).

const URL: String = "https://steamcommunity.com/sharedfiles/filedetails/?id="
## Plain headers (no cookies, no account): only the item number in the URL identifies anything.
const HEADERS: PackedStringArray = ["User-Agent: EAWR-Launcher (Workshop name lookup)", "Accept: */*"]
const OPEN: String = "<div class=\"workshopItemTitle\">"
## The title sits near the top of the page; nothing past this many characters is searched.
const SEARCH_LIMIT: int = 2 * 1024 * 1024


static func url(id: String) -> String:
	return URL + id.uri_encode()


## "" when the page has no title block (private, friends-only, removed, an error or a login page).
static func title(html: String) -> String:
	var text: String = html.left(SEARCH_LIMIT)
	var start: int = text.find(OPEN)
	if start < 0:
		return ""
	start += OPEN.length()
	var end: int = text.find("</div>", start)
	if end < 0 or end - start > 4096:
		return ""
	var tags: RegEx = RegEx.new()
	tags.compile("<[^>]*>")
	var inner: String = tags.sub(text.substr(start, end - start), "", true)
	return LayerNames._clean(unescape(inner))


static func unescape(text: String) -> String:
	var numeric: RegEx = RegEx.new()
	numeric.compile("&#(x[0-9a-fA-F]{1,6}|[0-9]{1,7});")
	var out: String = ""
	var at: int = 0
	for found: RegExMatch in numeric.search_all(text):
		out += _named(text.substr(at, found.get_start() - at))
		var digits: String = found.get_string(1)
		var code: int = digits.substr(1).hex_to_int() if digits.begins_with("x") else digits.to_int()
		out += String.chr(code) if code >= 32 and code <= 0x10FFFF and (code < 0xD800 or code > 0xDFFF) else " "
		at = found.get_end()
	return out + _named(text.substr(at))


static func _named(text: String) -> String:
	return text.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&#39;", "'") \
		.replace("&apos;", "'").replace("&nbsp;", " ").replace("&amp;", "&")

class_name LinkMaker
extends RefCounted
## Test helper: makes a directory link (a junction on Windows, a symlink elsewhere). The only test file that starts a process.


## True when the link was made; false when this platform or account cannot.
static func make(link: String, target: String) -> bool:
	var output: Array = []
	if OS.get_name() == "Windows":
		return OS.execute("cmd.exe", ["/c", "mklink", "/J", link.replace("/", "\\"), target.replace("/", "\\")], output, true) == 0
	return OS.execute("ln", ["-s", target, link], output, true) == 0

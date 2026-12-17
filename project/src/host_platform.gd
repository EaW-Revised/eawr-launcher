class_name HostPlatform
extends RefCounted
## Which systems share a behaviour.

const MACOS: String = "macOS"


## Linux and macOS: EAWR's native launcher is the same POSIX program there (the heartbeat file, a process group per child,
## the saved game folder), and this launcher ends its children by group.
static func posix(platform: String = OS.get_name()) -> bool:
	return platform == "Linux" or platform == MACOS

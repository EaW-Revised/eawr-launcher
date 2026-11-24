class_name ReplayPlayHook
extends RefCounted
## Rig window checks that cannot click: in a replay run, `--eawr-test-play-after-frames <n>` presses Play for a
## made-up profile after n frames, handing `--eawr-test-game-root <folder>` to the launch request. The real Play
## handler runs (launch request, window placement); no service is involved. Absent outside replay runs.

var frame: int = -1
var root: String = ""


func _init(arguments: Dictionary) -> void:
	if arguments.has("--eawr-mods-replay"):
		frame = int(str(arguments.get("--eawr-test-play-after-frames", "-1")))
		root = str(arguments.get("--eawr-test-game-root", ""))


func due(frames: int) -> bool:
	return frame >= 0 and frames == frame


func profile() -> Dictionary:
	return {"id": "window-probe", "launch": {"render_thread": "separate", "frame_rate_limit": 60}}

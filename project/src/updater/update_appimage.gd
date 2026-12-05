class_name UpdateAppImage
extends RefCounted
## Linux self-update: a running AppImage replaces its own file. The new image is downloaded next to it (same
## filesystem, so the final rename is atomic), verified by size and SHA-256 BEFORE the old image is touched, made
## executable, and swapped in with the old image kept as "<name>.previous" until the new one confirms it started.
## The restart is a small /bin/sh watchdog (it does not depend on either image being mounted): it waits for this
## process to end, starts the new image, and puts the old image back if no confirmation arrives in time.
## Nothing here runs on Windows.

const CONFIRM_SECONDS: int = 40
const EXECUTABLE_MODE: int = 493  # 0o755
const CONFIRM_FILE: String = "appimage-confirm"

## sh watchdog. $1 old pid, $2 image, $3 previous, $4 confirm file, $5 seconds, rest: arguments for the new image.
const WATCHDOG: String = """old=$1; image=$2; previous=$3; confirm=$4; limit=$5; shift 5
i=0
while kill -0 "$old" 2>/dev/null && [ "$i" -lt 30 ]; do sleep 1; i=$((i+1)); done
rm -f "$confirm"
"$image" "$@" &
new=$!
i=0
while [ "$i" -lt "$limit" ]; do
  if [ -e "$confirm" ]; then rm -f "$previous"; exit 0; fi
  kill -0 "$new" 2>/dev/null || break
  sleep 1; i=$((i+1))
done
if [ -e "$confirm" ]; then rm -f "$previous"; exit 0; fi
kill "$new" 2>/dev/null; sleep 1; kill -9 "$new" 2>/dev/null
if [ -e "$previous" ]; then mv -f "$previous" "$image" && chmod +x "$image" && "$image" "$@" & fi
exit 1
"""


## The running image's path ($APPIMAGE), or "".
static func running_image() -> String:
	return OS.get_environment("APPIMAGE") if UpdateRules.is_linux_name(OS.get_name()) else ""


static func part_path(image: String, version: String) -> String:
	return image.get_base_dir().path_join(".%s.%s.part" % [image.get_file(), version])


static func previous_path(image: String) -> String:
	return image + ".previous"


## "" when `path` is the finished image the manifest describes, else why not. Run before the old image is touched.
static func verify(path: String, size: int, sha256: String) -> String:
	if not FileAccess.file_exists(path):
		return "the downloaded image is missing"
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "the downloaded image cannot be read"
	var length: int = file.get_length()
	file.close()
	if length != size:
		return "the downloaded image has the wrong size"
	if FileAccess.get_sha256(path).to_lower() != sha256.to_lower():
		return "the downloaded image does not match its hash"
	return ""


## Swaps `staged` in for `image`, keeping the old file as previous_path(image). "" on success; any failure leaves
## (or puts back) the original image and the staged file untouched where possible.
static func swap(image: String, staged: String, size: int, sha256: String) -> String:
	if image.is_empty() or staged.get_base_dir() != image.get_base_dir():
		return "the new image must be next to the running image"
	var wrong: String = verify(staged, size, sha256)
	if not wrong.is_empty():
		return wrong
	if UpdateRules.is_linux_name(OS.get_name()) and FileAccess.set_unix_permissions(staged, EXECUTABLE_MODE) != OK:
		return "the new image could not be made executable"
	var previous: String = previous_path(image)
	if FileAccess.file_exists(previous):
		DirAccess.remove_absolute(previous)
	if DirAccess.rename_absolute(image, previous) != OK:
		return "the running image could not be set aside"
	if DirAccess.rename_absolute(staged, image) != OK:
		DirAccess.rename_absolute(previous, image)
		return "the new image could not be put in place; the old one was kept"
	return ""


## Undo a swap that was not confirmed (used by the watchdog's logic in tests and by a manual recovery at start).
static func restore(image: String) -> bool:
	var previous: String = previous_path(image)
	if not FileAccess.file_exists(previous):
		return false
	return DirAccess.rename_absolute(previous, image) == OK


static func confirm_path(updates_root: String) -> String:
	return updates_root.path_join(CONFIRM_FILE)


## The new image calls this once its window is up: the watchdog then drops the old image.
static func confirm_start(updates_root: String) -> void:
	if running_image().is_empty():
		return
	DirAccess.make_dir_recursive_absolute(updates_root)
	var file: FileAccess = FileAccess.open(confirm_path(updates_root), FileAccess.WRITE)
	if file != null:
		file.store_string("ok")
		file.close()


## Arguments of "/bin/sh" that run WATCHDOG (values are positional parameters, never part of the script text).
static func watchdog_arguments(old_pid: int, image: String, updates_root: String, new_arguments: PackedStringArray,
		seconds: int = CONFIRM_SECONDS) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray(["-c", WATCHDOG, "eawr-update", str(old_pid), image,
		previous_path(image), confirm_path(updates_root), str(seconds)])
	result.append_array(new_arguments)
	return result

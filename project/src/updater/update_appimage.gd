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
const HANDOFF_ENV: String = "EAWR_APPIMAGE_HANDOFF"
const SELF_CHECK_SECONDS: int = 30

## Values are positional parameters; the confirmation includes the started manager's PID.
const WATCHDOG: String = """old=$1; image=$2; previous=$3; confirm=$4; limit=$5; id=$6; pending=$7; active=$8; shift 8
extracted=$1; shift
if [ "$extracted" = 1 ]; then export APPIMAGE_EXTRACT_AND_RUN=1; fi
printf '%s' "$$" > "$pending.watchdog" || exit 1
i=0
while kill -0 "$old" 2>/dev/null && [ "$i" -lt 30 ]; do sleep 1; i=$((i+1)); done
rm -f "$confirm"
EAWR_APPIMAGE_HANDOFF="$id" "$image" "$@" &
new=$!
i=0
while [ "$i" -lt "$limit" ]; do
  if [ -e "$confirm" ]; then
    pid=$(cat "$confirm")
    while [ "$pid" -gt 1 ] 2>/dev/null; do
      if [ "$pid" = "$new" ]; then
        if mv -f "$pending" "$active"; then rm -f "$previous" "$confirm" "$pending.watchdog"; exit 0; fi
        break
      fi
      pid=$(sed -n 's/^PPid:[[:space:]]*//p' "/proc/$pid/status" 2>/dev/null)
    done
  fi
  kill -0 "$new" 2>/dev/null || break
  sleep 1; i=$((i+1))
done
kill "$new" 2>/dev/null; sleep 1; kill -9 "$new" 2>/dev/null
if [ -e "$previous" ]; then
  if mv -f "$previous" "$image" && chmod +x "$image"; then
    mv -f "$pending" "$image.update-failed" || exit 1
    rm -f "$pending.watchdog" "$confirm"
    "$image" "$@" &
  else
    echo 'eawr-updater: could not restore the previous AppImage' >&2
  fi
fi
exit 1
"""


## The running image's path ($APPIMAGE), or "".
static func running_image() -> String:
	return OS.get_environment("APPIMAGE") if UpdateRules.is_linux_name(OS.get_name()) else ""


static func extraction_requested(environment: String, appdir: String) -> bool:
	return not environment.is_empty() or appdir.get_file().begins_with("appimage_extracted_")


static func extracted_run() -> bool:
	return extraction_requested(OS.get_environment("APPIMAGE_EXTRACT_AND_RUN"), OS.get_environment("APPDIR"))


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


## The marker and successful exit are both required; timeout also terminates a hung image.
static func self_check(path: String) -> Dictionary:
	if FileAccess.set_unix_permissions(path, EXECUTABLE_MODE) != OK:
		return {"ok": false, "reason": "could not make image executable", "stderr": ""}
	return UpdateApply.check_image(path, SELF_CHECK_SECONDS, extracted_run())


## Swaps `staged` in for `image`, keeping the old file as previous_path(image). "" on success; any failure leaves
## (or puts back) the original image and the staged file untouched where possible.
static func swap(image: String, staged: String, size: int, sha256: String, journal: String = "") -> String:
	if image.is_empty() or staged.get_base_dir() != image.get_base_dir():
		return "the new image must be next to the running image"
	var wrong: String = verify(staged, size, sha256)
	if not wrong.is_empty():
		return wrong
	if UpdateRules.is_linux_name(OS.get_name()) and FileAccess.set_unix_permissions(staged, EXECUTABLE_MODE) != OK:
		return "the new image could not be made executable"
	var previous: String = previous_path(image)
	if FileAccess.file_exists(previous):
		return "an earlier update is still awaiting recovery"
	if DirAccess.copy_absolute(image, previous) != OK:
		return "the running image could not be set aside"
	if not journal.is_empty():
		var pending: Dictionary = UpdateJsonFile.read(journal)
		pending["phase"] = "ready"
		if not UpdateJsonFile.write(journal, pending):
			return "the recovery copy could not be recorded"
	if DirAccess.rename_absolute(staged, image) != OK:
		if DirAccess.remove_absolute(previous) != OK:
			return "the new image could not be put in place; the old image and recovery copy were kept"
		return "the new image could not be put in place; the old one was kept"
	return ""


## Undo a swap that was not confirmed (used by the watchdog's logic in tests and by a manual recovery at start).
static func restore(image: String) -> bool:
	var previous: String = previous_path(image)
	if not FileAccess.file_exists(previous):
		return false
	return DirAccess.rename_absolute(previous, image) == OK


## Recover an interrupted handoff only after neither its manager nor its watchdog is alive.
static func recover(image: String) -> String:
	var pending: Dictionary = UpdateJsonFile.read(pending_path(image))
	if pending.is_empty():
		if FileAccess.file_exists(pending_path(image)):
			return "the AppImage recovery journal cannot be read"
		if FileAccess.file_exists(previous_path(image)):
			var active: Dictionary = UpdateJsonFile.read(active_path(image))
			var hash: String = str(active.get("sha256", ""))
			if not hash.is_empty() and FileAccess.file_exists(image) and FileAccess.get_sha256(image) == hash:
				if DirAccess.remove_absolute(previous_path(image)) != OK:
					return "the confirmed AppImage recovery copy could not be removed"
			elif not restore(image):
				return "the previous AppImage could not be restored"
		return ""
	var owner: int = UpdateData.integer(pending.get("owner", 0))
	var watcher_file: String = pending_path(image) + ".watchdog"
	var watcher: int = int(FileAccess.get_file_as_string(watcher_file)) if FileAccess.file_exists(watcher_file) else 0
	if process_exists(owner) or process_exists(watcher):
		return ""
	if FileAccess.file_exists(previous_path(image)):
		if str(pending.get("phase", "ready")) == "preparing":
			if DirAccess.remove_absolute(previous_path(image)) != OK:
				return "the incomplete recovery copy could not be removed"
		elif not restore(image):
			return "the previous AppImage could not be restored"
	if DirAccess.rename_absolute(pending_path(image), image + ".update-failed") != OK:
		return "the AppImage recovery failure could not be recorded"
	DirAccess.remove_absolute(pending_path(image) + ".watchdog")
	DirAccess.remove_absolute(confirm_path(image, str(pending.get("id", ""))))
	return ""


static func process_exists(pid: int) -> bool:
	if pid <= 0:
		return false
	if UpdateRules.is_linux_name(OS.get_name()):
		return DirAccess.dir_exists_absolute("/proc/%d" % pid)
	return OS.is_process_running(pid)


static func pending_path(image: String) -> String:
	return image + ".update-pending"


static func active_path(image: String) -> String:
	return image + ".update-active"


static func confirm_path(image: String, id: String) -> String:
	return image + ".confirm-" + id


## The new image calls this once its window is up: the watchdog then drops the old image.
static func confirm_start(_updates_root: String) -> void:
	var image: String = running_image()
	if image.is_empty():
		return
	var pending: Dictionary = UpdateJsonFile.read(pending_path(image))
	var id: String = OS.get_environment(HANDOFF_ENV)
	OS.unset_environment(HANDOFF_ENV)
	if id.is_empty() or id != str(pending.get("id", "")):
		return
	var file: FileAccess = FileAccess.open(confirm_path(image, id), FileAccess.WRITE)
	if file != null:
		file.store_string(str(OS.get_process_id()))
		file.close()


## Arguments of "/bin/sh" that run WATCHDOG (values are positional parameters, never part of the script text).
static func watchdog_arguments(old_pid: int, image: String, id: String, new_arguments: PackedStringArray,
		seconds: int = CONFIRM_SECONDS, extracted: bool = false) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray(["-c", WATCHDOG, "eawr-update", str(old_pid), image,
		previous_path(image), confirm_path(image, id), str(seconds), id, pending_path(image), active_path(image), "1" if extracted else "0"])
	result.append_array(new_arguments)
	return result

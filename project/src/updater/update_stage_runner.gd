class_name UpdateStageRunner
extends RefCounted
## Runs UpdateStage (the archive check, extraction and per-file check after a download) on a worker thread, so a
## large update never stalls the window (launcher#58). The main thread only waits a frame at a time, reports progress
## and passes on a cancel; then it puts the verified folder in place.

## 0..1 while the worker runs.
signal progressed(fraction: float)

## Test seam: the job cancels itself after this many bytes (-1 = never), to cancel "half way" deterministically.
var cancel_after_bytes: int = -1

var _thread: Thread = null
var _job: ZipImportJob = null


## True while a worker thread is running (or finished but not yet joined).
func is_running() -> bool:
	return _thread != null


## Stops the worker at its next step; it then removes its half-extracted folder.
func cancel() -> void:
	if _job != null:
		_job.cancel()


## The client (and with it this runner) is freed, e.g. the launcher closes: never leave a thread behind.
func _notification(what: int) -> void:
	# Inline: a method call on self is not possible during predelete.
	if what == NOTIFICATION_PREDELETE and _thread != null:
		_job.cancel()
		_thread.wait_to_finish()


## Cancels and joins a running worker.
func shutdown() -> void:
	if _thread != null:
		_job.cancel()
		_thread.wait_to_finish()
		_thread = null
		_job = null


## Checks and extracts `archive_path` into `target` (a leftover there is removed first) off the main thread and
## returns UpdateStage.run()'s result.
## `allowed` is asked every frame; when it turns false (updates switched off) the worker is cancelled.
func stage(archive_path: String, manifest: Dictionary, target: String, allowed: Callable) -> Dictionary:
	if _thread != null:
		return {"ok": false, "error": "an update is already being verified"}
	var job: ZipImportJob = start(archive_path, manifest, target)
	if job == null:
		return {"ok": false, "error": "no worker thread could be started"}
	var shown: int = -1
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	while _job == job and not job.is_finished():
		await tree.process_frame
		if not allowed.call():
			job.cancel()
		var state: Dictionary = job.progress()
		var fraction: float = clampf(float(UpdateData.integer(state["done"])) / float(maxi(UpdateData.integer(state["total"]), 1)), 0.0, 1.0)
		if int(fraction * 100.0) != shown and not job.is_cancelled():
			shown = int(fraction * 100.0)
			progressed.emit(fraction)
	return finish(job)


## Starts the worker thread (null when none could be started). Tests drive start / finish directly.
func start(archive_path: String, manifest: Dictionary, target: String) -> ZipImportJob:
	UpdateStore.remove_tree(target)
	var job: ZipImportJob = ZipImportJob.new()
	job.cancel_after_bytes = cancel_after_bytes
	var thread: Thread = Thread.new()
	# The worker gets its own copy: the panel may replace or clear the client's manifest while it runs.
	if thread.start(UpdateStage.run.bind(archive_path, manifest.duplicate(true), target, job)) != OK:
		return null
	_thread = thread
	_job = job
	return job


## Joins the worker once `job` is finished (or after shutdown() joined it) and returns its result.
func finish(job: ZipImportJob) -> Dictionary:
	if _job == job:
		_thread.wait_to_finish()
		_thread = null
		_job = null
	if not job.is_finished():
		return {"ok": false, "error": UpdateStage.CANCELLED, "cancelled": true}
	return job.result()


## Replaces `folder` with the verified `folder`.new and writes the marker; "" when done, else the reason.
## A crash between the rename and the marker leaves a folder without ".verified": it is never selectable.
static func put_in_place(store: UpdateStore, version: String, manifest_sha256: String) -> String:
	var folder: String = store.version_dir(version)
	UpdateStore.remove_tree(folder)
	var renamed: Error = DirAccess.rename_absolute(folder + ".new", folder)
	if renamed != OK:
		UpdateStore.remove_tree(folder + ".new")
		return "The new version could not be put in place (rename Error %d: %s)." % [renamed, error_string(renamed)]
	if not store.mark_verified(version, manifest_sha256):
		return "The new version could not be marked verified; the selected version is unchanged."
	return ""

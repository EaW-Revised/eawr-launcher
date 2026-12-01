class_name UpdateFileWork
extends RefCounted
## The whole-file work of an archive download (launcher#128): the hash of a kept or arrived archive, the copy that
## replaces a rename Windows refused, and the append of a resumed piece. The real archive is about 125 MB, seconds on a
## slow disk, so all of it runs on a worker thread; the main thread only waits a frame at a time and passes on a cancel
## (as UpdateStageRunner does for the staging, launcher#58). It reports no progress: a hash is not the download, so the
## download bar must not run 0-100 % for it (launcher#132).

## Test seam: the job cancels itself after this many bytes (-1 = never), to cancel "half way" deterministically.
var cancel_after_bytes: int = -1

var _thread: Thread = null
var _job: ZipImportJob = null


## True while a worker thread is running (or finished but not yet joined).
func is_running() -> bool:
	return _thread != null


## The download (and with it this helper) is freed, e.g. the launcher closes: never leave a thread behind.
func _notification(what: int) -> void:
	# Inline: a method call on self is not possible during predelete.
	if what == NOTIFICATION_PREDELETE and _thread != null:
		_job.cancel()
		_thread.wait_to_finish()


## {"sha256": the file's SHA-256 ("" when unreadable), "cancelled"}. `stop` is asked every frame.
func hash_file(path: String, stop: Callable) -> Dictionary:
	return await run(UpdateFileWork.hash_job.bind(path), stop)


## See copy_job.
func copy_file(source: String, target: String, stop: Callable) -> Dictionary:
	return await run(UpdateFileWork.copy_job.bind(source, target), stop)


## See append_job. Not cancellable: it always leaves `part_path` a whole prefix of the archive.
func append_file(part_path: String, next: String) -> Dictionary:
	return await run(UpdateFileWork.append_job.bind(part_path, next), Callable())


## Runs `work` (a thread body that takes the job first, its other arguments bound) on a worker thread and awaits its result frame by frame.
## While another job still runs it waits for that one first (launcher#132): a "busy" answer would read as "no match"
## to the callers, and that can delete a good file. A cancel while it waits is reported as a cancel.
func run(work: Callable, stop: Callable) -> Dictionary:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	while _thread != null:
		if stop.is_valid() and UpdateData.flag(stop.call()):
			return {"cancelled": true, "error": UpdateStage.CANCELLED}
		if _job.is_finished():
			# Its own caller reads the result from the job; joining here only frees the worker.
			finish(_job)
		else:
			await tree.process_frame
	var job: ZipImportJob = start(work)
	if job == null:
		# No thread could be started: do the work here, as before launcher#128.
		job = ZipImportJob.new()
		work.call(job)
		return job.result()
	while _job == job and not job.is_finished():
		await tree.process_frame
		if stop.is_valid() and UpdateData.flag(stop.call()):
			job.cancel()
	return finish(job)


## Starts `work` on the worker thread (null when none could be started). Tests drive start / finish directly.
func start(work: Callable) -> ZipImportJob:
	if _thread != null:
		return null
	var job: ZipImportJob = ZipImportJob.new()
	job.cancel_after_bytes = cancel_after_bytes
	var thread: Thread = Thread.new()
	# The job comes first: call() arguments go before the ones bound into `work`.
	if thread.start(func() -> void: work.call(job)) != OK:
		return null
	_thread = thread
	_job = job
	return job


## Joins the worker once `job` is finished (or after the predelete join) and returns its result.
func finish(job: ZipImportJob) -> Dictionary:
	if _job == job:
		_thread.wait_to_finish()
		_thread = null
		_job = null
	if not job.is_finished():
		return {"cancelled": true, "error": UpdateStage.CANCELLED}
	return job.result()


## Thread body: {"sha256", "cancelled"}.
static func hash_job(job: ZipImportJob, path: String) -> void:
	job.set_total(_length(path))
	var digest: String = UpdateStage.file_sha256(path, job)
	job.finish({"sha256": digest, "cancelled": digest.is_empty() and job.is_cancelled()})


## Thread body: copies `source` to `target` (which must not exist) and hashes each file once: the source while it is
## copied, the target after. {"verified": the copy has the source's bytes, "copied": Error, "source_sha256" (only
## when the whole source was read), "cancelled"}. An unverified or cancelled copy is removed; `source` is never touched.
static func copy_job(job: ZipImportJob, source: String, target: String) -> void:
	var result: Dictionary = {"verified": false, "copied": OK, "source_sha256": "", "cancelled": false}
	var input: FileAccess = FileAccess.open(source, FileAccess.READ)
	if input == null:
		result["copied"] = FileAccess.get_open_error()
		job.finish(result)
		return
	var output: FileAccess = FileAccess.open(target, FileAccess.WRITE)
	if output == null:
		result["copied"] = FileAccess.get_open_error()
		input.close()
		job.finish(result)
		return
	var left: int = input.get_length()
	job.set_total(2 * left)
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	var copied: Error = OK
	while left > 0 and not job.is_cancelled():
		var chunk: PackedByteArray = input.get_buffer(mini(UpdateStage.BUFFER, left))
		if chunk.is_empty():
			copied = ERR_FILE_CANT_READ
			break
		context.update(chunk)
		output.store_buffer(chunk)
		if output.get_error() != OK:
			copied = output.get_error()
			break
		left -= chunk.size()
		job.add_done(chunk.size())
	output.flush()
	if copied == OK and output.get_error() != OK:
		copied = output.get_error()
	input.close()
	output.close()
	result["copied"] = copied
	var cancelled: bool = job.is_cancelled()
	if copied == OK and left == 0 and not cancelled:
		result["source_sha256"] = context.finish().hex_encode()
		var written: String = UpdateStage.file_sha256(target, job)
		cancelled = written.is_empty() and job.is_cancelled()
		result["verified"] = not cancelled and written == str(result["source_sha256"])
	result["cancelled"] = cancelled
	if not UpdateData.flag(result["verified"]):
		DirAccess.remove_absolute(target)
	job.finish(result)


## Thread body: appends `next` to `part_path`. {"ok": every byte written}. Ignores a cancel on purpose: a half append
## would still be a prefix, but a whole one keeps the next resume simple.
static func append_job(job: ZipImportJob, part_path: String, next: String) -> void:
	var source: FileAccess = FileAccess.open(next, FileAccess.READ)
	var target: FileAccess = FileAccess.open(part_path, FileAccess.READ_WRITE)
	if source == null or target == null:
		if source != null:
			source.close()
		if target != null:
			target.close()
		job.finish({"ok": false})
		return
	job.set_total(source.get_length())
	target.seek_end()
	var written: bool = true
	while written and source.get_position() < source.get_length():
		var chunk: PackedByteArray = source.get_buffer(UpdateStage.BUFFER)
		target.store_buffer(chunk)
		written = not chunk.is_empty() and target.get_error() == OK
		job.add_done(chunk.size())
	target.flush()
	written = written and target.get_error() == OK
	source.close()
	target.close()
	job.finish({"ok": written})


static func _length(path: String) -> int:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return 0
	var size: int = file.get_length()
	file.close()
	return size

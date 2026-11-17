class_name UpdateJsonFile
extends RefCounted
## Small JSON files of the updater, written by temp file + rename so a reader never sees half a file.


static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text: String = file.get_as_text()
	file.close()
	var json: JSON = JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	return json.data


static func write(path: String, document: Dictionary) -> bool:
	var temp: String = path + ".tmp"
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(document, "\t"))
	file.flush()
	file.close()
	var renamed: Error = DirAccess.rename_absolute(temp, path)
	if renamed != OK:
		print("eawr-updater: JSON replacement failed: Error %d (%s)" % [renamed, error_string(renamed)])
	return renamed == OK

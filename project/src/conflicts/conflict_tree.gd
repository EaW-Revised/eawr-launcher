class_name ConflictTree
extends RefCounted
## The folder tree of one section of the file view: one node per folder with its file count and the other mods in
## it, one-child folder chains merged, and one node per .meg that is not used at all. No UI here.

## A folder with at most this many files starts open; a skipped archive never does.
const OPEN_UP_TO: int = 4

var name: String = ""
## Folder path from the section root, "/" separated; "meg:<archive>/…" under a skipped archive.
var path: String = ""
## Set on a skipped archive's own node: why the whole archive is not used.
var archive_reason: String = ""
var count: int = 0
var others: Dictionary = {}
var folders: Dictionary = {}
var files: Array[Dictionary] = []


## The tree of `rows`; each row is an entry of ConflictSource.
static func build(rows: Array[Dictionary]) -> ConflictTree:
	var root: ConflictTree = ConflictTree.new()
	for entry: Dictionary in rows:
		var parts: PackedStringArray = str(entry.get("path", "")).split("/")
		var node: ConflictTree = root
		var archive: String = str(entry.get("archive", ""))
		var other: String = str(entry.get("other", ""))
		root._add(other)
		if not archive.is_empty():
			node = root._child("meg:" + archive, archive)
			node.archive_reason = str(entry.get("reason", ""))
			node._add(other)
		for index: int in parts.size() - 1:
			node = node._child(parts[index], parts[index])
			node._add(other)
		node.files.append(entry)
	return root


## The child folders to show, skipped archives first, each with its one-child chain folded into its label.
func shown_folders() -> Array[ConflictTree]:
	var keys: Array = folders.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		var a_meg: bool = a.begins_with("meg:")
		return a_meg if a_meg != b.begins_with("meg:") else a.naturalnocasecmp_to(b) < 0)
	var result: Array[ConflictTree] = []
	for key: String in keys:
		var node: ConflictTree = folders[key]
		result.append(node if key.begins_with("meg:") else node._merged())
	return result


func starts_open() -> bool:
	return archive_reason.is_empty() and count <= OPEN_UP_TO


## The one other mod of every file under this folder, "several" for more, "" for none.
func other_text(source: ConflictSource) -> String:
	var keys: Array = others.keys()
	if keys.is_empty():
		return ""
	return source.layer_name(str(keys[0])) if keys.size() == 1 else "several"


## Every entry under this folder.
func all_files() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	result.append_array(files)
	for node: ConflictTree in folders.values():
		result.append_array(node.all_files())
	return result


## The rows left after the filter text, the "Against" mod and "Hide identical copies".
static func filtered(rows: Array[Dictionary], text: String, against: String, hide_identical: bool,
		source: ConflictSource) -> Array[Dictionary]:
	var wanted: String = text.strip_edges().to_lower()
	var result: Array[Dictionary] = []
	for entry: Dictionary in rows:
		var other: String = str(entry.get("other", ""))
		if not against.is_empty() and other != against:
			continue
		if hide_identical and entry.get("identical", false) == true:
			continue
		if not wanted.is_empty():
			var haystack: String = "%s %s %s %s" % [entry.get("path", ""), source.layer_name(other) if not other.is_empty() else "",
				entry.get("reason", ""), entry.get("archive", "")]
			if not haystack.to_lower().contains(wanted):
				continue
		result.append(entry)
	return result


## A long name cut in the middle, keeping its start and its extension; at most `most` characters.
static func middle(text: String, most: int) -> String:
	if most < 5 or text.length() <= most:
		return text
	var tail: int = ceili((most - 1) * 0.45)
	return text.left(most - 1 - tail) + "…" + text.right(tail)


func _child(key: String, label: String) -> ConflictTree:
	if not folders.has(key):
		var node: ConflictTree = ConflictTree.new()
		node.name = label
		node.path = key if path.is_empty() else path + "/" + key
		folders[key] = node
	return folders[key]


func _add(other: String) -> void:
	count += 1
	if not other.is_empty():
		others[other] = true


func _merged() -> ConflictTree:
	var node: ConflictTree = self
	var label: String = name
	while node.folders.size() == 1 and node.files.is_empty():
		node = node.folders.values()[0]
		label += "/" + node.name
	if node == self:
		return self
	var folded: ConflictTree = ConflictTree.new()
	folded.name = label
	folded.path = node.path
	folded.count = node.count
	folded.others = node.others
	folded.folders = node.folders
	folded.files = node.files
	return folded

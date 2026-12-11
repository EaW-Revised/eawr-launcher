class_name FunctionalDiff
extends RefCounted
## The side-by-side comparison of two text copies, where only changes that matter to the game count.
## Lines are matched first (by their tokens), then the tokens inside the stretches whose lines differ, so a file
## laid out differently still matches.


## Whether the two copies only differ in layout and comments ("No functional differences").
static func same(left: PackedByteArray, right: PackedByteArray, path: String) -> bool:
	if left == right:
		return true
	if TextDecode.has_nul(left) or TextDecode.has_nul(right):
		return false
	return DiffTokens.read(TextDecode.decode(left), path, false).values == DiffTokens.read(TextDecode.decode(right), path, false).values


## {plus, minus, rows, changes}: a row is [left line or -1, right line or -1, left changed, right changed];
## `changes` holds the first row of every run of changed rows. plus/minus count changed lines of right/left.
static func compare(left_text: String, right_text: String, path: String, comments: bool) -> Dictionary:
	var a: DiffTokens = DiffTokens.read(left_text, path, comments)
	var b: DiffTokens = DiffTokens.read(right_text, path, comments)
	var ids: Dictionary = {}
	var a_ids: PackedInt32Array = _ids(a.values, ids)
	var b_ids: PackedInt32Array = _ids(b.values, ids)
	var match_of: PackedInt32Array = _match(a, a_ids, b, b_ids)
	var matched_b: PackedByteArray = PackedByteArray()
	matched_b.resize(b_ids.size())
	var gone: Dictionary = {}
	for index: int in a_ids.size():
		if match_of[index] < 0:
			_mark(gone, a.first[index], a.last[index])
		else:
			matched_b[match_of[index]] = 1
	var came: Dictionary = {}
	for index: int in b_ids.size():
		if matched_b[index] == 0:
			_mark(came, b.first[index], b.last[index])
	var rows: Array = _rows(a, b, match_of, gone, came, _line_count(left_text), _line_count(right_text))
	var changes: PackedInt32Array = PackedInt32Array()
	var before: bool = false
	for index: int in rows.size():
		var changed: bool = rows[index][2] or rows[index][3]
		if changed and not before:
			changes.append(index)
		before = changed
	return {"plus": came.size(), "minus": gone.size(), "rows": rows, "changes": changes}


static func _ids(values: PackedStringArray, ids: Dictionary) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	out.resize(values.size())
	for index: int in values.size():
		out[index] = ids.get_or_add(values[index], ids.size())
	return out


static func _match(a: DiffTokens, a_ids: PackedInt32Array, b: DiffTokens, b_ids: PackedInt32Array) -> PackedInt32Array:
	var lines: Dictionary = {}
	var a_starts: PackedInt32Array = PackedInt32Array()
	var b_starts: PackedInt32Array = PackedInt32Array()
	var a_lines: PackedInt32Array = _line_ids(a, a_ids, lines, a_starts)
	var b_lines: PackedInt32Array = _line_ids(b, b_ids, lines, b_starts)
	var line_match: PackedInt32Array = SequenceMatch.match_ids(a_lines, b_lines)
	var match_of: PackedInt32Array = PackedInt32Array()
	match_of.resize(a_ids.size())
	match_of.fill(-1)
	var a_done: int = 0
	var b_done: int = 0
	for index: int in a_lines.size() + 1:
		var other: int = b_lines.size() if index == a_lines.size() else line_match[index]
		if other < 0:
			continue
		var a_at: int = a_starts[index]
		var b_at: int = b_starts[other]
		if a_at > a_done and b_at > b_done:
			var inner: PackedInt32Array = SequenceMatch.match_ids(a_ids.slice(a_done, a_at), b_ids.slice(b_done, b_at))
			for step: int in inner.size():
				if inner[step] >= 0:
					match_of[a_done + step] = b_done + inner[step]
		if index == a_lines.size():
			break
		var count: int = a_starts[index + 1] - a_at
		for step: int in count:
			match_of[a_at + step] = b_at + step
		a_done = a_at + count
		b_done = b_at + count
	return match_of


## One id per line that holds tokens (equal ids = equal tokens); `starts` gets each one's first token and the end.
static func _line_ids(tokens: DiffTokens, ids: PackedInt32Array, known: Dictionary, starts: PackedInt32Array) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	var from: int = 0
	for index: int in range(1, ids.size() + 1):
		if index == ids.size() or tokens.first[index] != tokens.first[from]:
			var key: PackedInt32Array = ids.slice(from, index)
			var id: int = known.get_or_add(key, known.size())
			out.append(id)
			starts.append(from)
			from = index
	starts.append(ids.size())
	return out


static func _mark(lines: Dictionary, from: int, to: int) -> void:
	for line: int in range(from, to + 1):
		lines[line] = true


static func _line_count(text: String) -> int:
	if text.is_empty():
		return 0
	return text.count("\n") + (0 if text.ends_with("\n") else 1)


## Unchanged lines stand beside their partner; what lies between two such pairs is laid out top-aligned.
static func _rows(a: DiffTokens, b: DiffTokens, match_of: PackedInt32Array, gone: Dictionary, came: Dictionary, a_count: int, b_count: int) -> Array:
	var rows: Array = []
	var a_next: int = 0
	var b_next: int = 0
	var anchors: Array[Vector2i] = []
	var last: Vector2i = Vector2i(-1, -1)
	for index: int in match_of.size():
		var other: int = match_of[index]
		if other < 0:
			continue
		var pair: Vector2i = Vector2i(a.first[index], b.first[other])
		if pair.x > last.x and pair.y > last.y and not gone.has(pair.x) and not came.has(pair.y):
			anchors.append(pair)
			last = pair
	anchors.append(Vector2i(a_count, b_count))
	for anchor: Vector2i in anchors:
		var height: int = maxi(anchor.x - a_next, anchor.y - b_next)
		for step: int in height:
			var left: int = a_next + step if a_next + step < anchor.x else -1
			var right: int = b_next + step if b_next + step < anchor.y else -1
			rows.append([left, right, gone.has(left), came.has(right)])
		if anchor.x < a_count or anchor.y < b_count:
			rows.append([anchor.x, anchor.y, false, false])
		a_next = anchor.x + 1
		b_next = anchor.y + 1
	return rows

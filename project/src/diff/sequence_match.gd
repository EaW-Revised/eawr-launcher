class_name SequenceMatch
extends RefCounted
## Which items of two sequences of ids stay: a histogram diff (as git's). It anchors on the rarest common items and
## works outwards, so large files with a few changes take about linear time. A stretch with nothing rare enough to
## anchor on (the same few lines over and over) is matched by Myers' shortest edit script instead.

## An item this often in one stretch is no anchor.
const MAX_REPEATS: int = 64
## Myers gives up beyond this many changes in one stretch: that stretch then counts as replaced.
const MAX_EDITS: int = 2000


## Returns match_of[i] = the index in `b` that a[i] stays as, or -1. Matches never cross.
static func match_ids(a: PackedInt32Array, b: PackedInt32Array) -> PackedInt32Array:
	var match_of: PackedInt32Array = PackedInt32Array()
	match_of.resize(a.size())
	match_of.fill(-1)
	var todo: Array[Vector4i] = [Vector4i(0, a.size(), 0, b.size())]
	while not todo.is_empty():
		var region: Vector4i = todo.pop_back()
		var a_from: int = region.x
		var a_to: int = region.y
		var b_from: int = region.z
		var b_to: int = region.w
		while a_from < a_to and b_from < b_to and a[a_from] == b[b_from]:
			match_of[a_from] = b_from
			a_from += 1
			b_from += 1
		while a_from < a_to and b_from < b_to and a[a_to - 1] == b[b_to - 1]:
			a_to -= 1
			b_to -= 1
			match_of[a_to] = b_to
		if a_from >= a_to or b_from >= b_to:
			continue
		var found: Vector3i = _anchor(a, b, Vector4i(a_from, a_to, b_from, b_to))
		if found.z == 0:
			_shortest_edit(a, b, Vector4i(a_from, a_to, b_from, b_to), match_of)
			continue
		for step: int in found.z:
			match_of[found.x + step] = found.y + step
		todo.append(Vector4i(a_from, found.x, b_from, found.y))
		todo.append(Vector4i(found.x + found.z, a_to, found.y + found.z, b_to))
	return match_of


static func _shortest_edit(a: PackedInt32Array, b: PackedInt32Array, region: Vector4i, match_of: PackedInt32Array) -> void:
	var n: int = region.y - region.x
	var m: int = region.w - region.z
	var most: int = mini(n + m, MAX_EDITS)
	var offset: int = most + 1
	var reach: PackedInt32Array = PackedInt32Array()
	reach.resize(2 * most + 3)
	var trace: Array[PackedInt32Array] = []
	for edits: int in most + 1:
		trace.append(reach.slice(offset - edits - 1, offset + edits + 2))
		for k: int in range(-edits, edits + 1, 2):
			var down: bool = k == -edits or (k != edits and reach[offset + k - 1] < reach[offset + k + 1])
			var x: int = reach[offset + k + 1] if down else reach[offset + k - 1] + 1
			while x < n and x - k < m and a[region.x + x] == b[region.z + x - k]:
				x += 1
			reach[offset + k] = x
			if x >= n and x - k >= m:
				_walk_back(trace, Vector2i(n, m), region, match_of)
				return


## Follows the recorded reaches from the end to the start and marks the diagonal steps as matches.
static func _walk_back(trace: Array[PackedInt32Array], end: Vector2i, region: Vector4i, match_of: PackedInt32Array) -> void:
	var x: int = end.x
	var y: int = end.y
	for edits: int in range(trace.size() - 1, -1, -1):
		var seen: PackedInt32Array = trace[edits]
		var middle: int = edits + 1
		var k: int = x - y
		var down: bool = k == -edits or (k != edits and seen[middle + k - 1] < seen[middle + k + 1])
		var before_k: int = k + 1 if down else k - 1
		var before_x: int = seen[middle + before_k]
		var before_y: int = before_x - before_k
		while x > before_x and y > before_y:
			x -= 1
			y -= 1
			match_of[region.x + x] = region.z + y
		x = before_x
		y = before_y


## (start in a, start in b, length) of the longest common run through the rarest item; length 0 when none.
static func _anchor(a: PackedInt32Array, b: PackedInt32Array, region: Vector4i) -> Vector3i:
	var places: Dictionary = {}
	for index: int in range(region.x, region.y):
		var at: Array = places.get_or_add(a[index], [])
		if at.size() <= MAX_REPEATS:
			at.append(index)
	var best: Vector3i = Vector3i.ZERO
	var best_repeats: int = MAX_REPEATS + 1
	var j: int = region.z
	while j < region.w:
		var next: int = j + 1
		var candidates: Array = places.get(b[j], [])
		if not candidates.is_empty() and candidates.size() <= mini(best_repeats, MAX_REPEATS):
			for i: int in candidates:
				var start_a: int = i
				var start_b: int = j
				while start_a > region.x and start_b > region.z and a[start_a - 1] == b[start_b - 1]:
					start_a -= 1
					start_b -= 1
				var end_a: int = i + 1
				var end_b: int = j + 1
				while end_a < region.y and end_b < region.w and a[end_a] == b[end_b]:
					end_a += 1
					end_b += 1
				if candidates.size() < best_repeats or end_a - start_a > best.z:
					best = Vector3i(start_a, start_b, end_a - start_a)
					best_repeats = candidates.size()
				next = maxi(next, end_b)
		j = next
	return best

class_name SequenceMatch
extends RefCounted
## Which items of two sequences of ids stay: a histogram diff (as git's). It anchors on the rarest common items and
## works outwards, so large files with a few changes take about linear time.

## An item this often in one stretch is no anchor.
const MAX_REPEATS: int = 64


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
			continue
		for step: int in found.z:
			match_of[found.x + step] = found.y + step
		todo.append(Vector4i(a_from, found.x, b_from, found.y))
		todo.append(Vector4i(found.x + found.z, a_to, found.y + found.z, b_to))
	return match_of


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

class_name StringsDiff
extends RefCounted
## Two text databases (.dat) as sorted "key = text" lines: only the keys that were added, removed or changed.
## The service reads the .dat with the game's reader; `left` and `right` are its [key, text] rows.


## {added, removed, changed, rows}: a row is [key, left text or null, right text or null].
static func compare(left: Array, right: Array) -> Dictionary:
	var a: Array = _sorted(left)
	var b: Array = _sorted(right)
	var rows: Array = []
	var counts: Dictionary = {"added": 0, "removed": 0, "changed": 0}
	var i: int = 0
	var j: int = 0
	while i < a.size() or j < b.size():
		var left_key: String = str(a[i][0]) if i < a.size() else ""
		var right_key: String = str(b[j][0]) if j < b.size() else ""
		if j >= b.size() or (i < a.size() and left_key < right_key):
			rows.append([left_key, str(a[i][1]), null])
			counts["removed"] += 1
			i += 1
		elif i >= a.size() or right_key < left_key:
			rows.append([right_key, null, str(b[j][1])])
			counts["added"] += 1
			j += 1
		else:
			if str(a[i][1]) != str(b[j][1]):
				rows.append([left_key, str(a[i][1]), str(b[j][1])])
				counts["changed"] += 1
			i += 1
			j += 1
	counts["rows"] = rows
	return counts


## "key = text" on one line, or "" for the side that has no such key.
static func line(key: String, text: Variant) -> String:
	if text == null:
		return ""
	return "%s = %s" % [key, str(text).replace("\r", "").replace("\n", "\\n")]


static func _sorted(rows: Array) -> Array:
	var out: Array = rows.duplicate()
	out.sort_custom(func(x: Array, y: Array) -> bool:
		return str(x[0]) < str(y[0]) or (str(x[0]) == str(y[0]) and str(x[1]) < str(y[1])))
	return out

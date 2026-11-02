class_name RecordsSlices
extends RefCounted
## Helpers for a `records.get` answer fetched slice by slice (protocol 1.11 `tag_offset`).

## Most `records.get` requests made for one record; a larger tag list ends with a visible partial note.
const MAX_SLICES: int = 64
const PAGING_KEYS: Array[String] = ["truncated", "next_tag_offset", "tag_offset"]


## The gathered slices plus the last answer's tags as one list, without paging members.
static func merge(slices: Dictionary, last: Dictionary) -> Dictionary:
	var merged: Dictionary = slices.duplicate()
	var tags: Array[Dictionary] = ManagerState.rows(merged.get("tags"))
	tags.append_array(ManagerState.rows(last.get("tags")))
	merged["tags"] = tags
	for key: String in PAGING_KEYS:
		merged.erase(key)
	return merged


## Trailing note for the shown record: tags too large to show, and a slice chain stopped at the cap (`slice_count` requests made).
static func note(detail: Dictionary, slice_count: int) -> String:
	var text: String = ""
	var big: Array[String] = ManagerState.too_large_tags(detail)
	if not big.is_empty():
		text += " - %d tag(s) too large to show (name only): %s" % [big.size(), ", ".join(PackedStringArray(big))]
	if slice_count >= MAX_SLICES:
		text += " - only part of the tags loaded (stopped after %d requests)" % MAX_SLICES
	return text

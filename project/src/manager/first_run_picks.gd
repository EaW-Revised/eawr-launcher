class_name FirstRunPicks
extends RefCounted
## The mods picked in the first-run card, in the order they will load. #1 is the first pick and the lowest
## priority (a base mod); the highest number is the top row and wins files from the rows below it, as in the main
## list. A patch must load ABOVE its base, so a patch with a lower number than its base is warned about
## (never blocked) and `fix` moves it up.

signal changed

## index 0 = #1.
var _low_to_high: Array[String] = []
## key -> service row, so parents the service sent are used too.
var records: Dictionary = {}
var chains: ChainParents = ChainParents.new()


func keys_low_to_high() -> Array[String]:
	return _low_to_high.duplicate()


## Display order: top row = highest number.
func keys_top_first() -> Array[String]:
	var top: Array[String] = _low_to_high.duplicate()
	top.reverse()
	return top


func size() -> int:
	return _low_to_high.size()


func has(key: String) -> bool:
	return _low_to_high.has(key)


## The number shown beside a pick (first pick = 1), 0 when it is not picked.
func number(key: String) -> int:
	return _low_to_high.find(key) + 1


func set_keys(keys: Array[String]) -> void:
	_low_to_high = keys.duplicate()
	changed.emit()


func toggle(key: String) -> void:
	if has(key):
		remove(key)
	else:
		_low_to_high.append(key)
		changed.emit()


func remove(key: String) -> void:
	_low_to_high.erase(key)
	changed.emit()


## One step towards the top (a higher number).
func move_up(key: String) -> void:
	var index: int = _low_to_high.find(key)
	if index >= 0 and index < _low_to_high.size() - 1:
		_swap(index, index + 1)


## One step towards the bottom (a lower number).
func move_down(key: String) -> void:
	var index: int = _low_to_high.find(key)
	if index > 0:
		_swap(index, index - 1)


func can_move_up(key: String) -> bool:
	var index: int = _low_to_high.find(key)
	return index >= 0 and index < _low_to_high.size() - 1


func can_move_down(key: String) -> bool:
	return _low_to_high.find(key) > 0


## Pairs {patch, base} where the patch would load below a base it is a patch of.
func warnings() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for index: int in _low_to_high.size():
		var patch: String = _low_to_high[index]
		for base: String in chains.ancestors_of(patch, records):
			var base_index: int = _low_to_high.find(base)
			if base_index > index:
				found.append({"patch": patch, "base": base})
	return found


## Moves every misplaced patch just above its base. Returns whether anything moved.
func fix() -> bool:
	var moved: bool = false
	for _round: int in _low_to_high.size() * _low_to_high.size() + 1:
		var problems: Array[Dictionary] = warnings()
		if problems.is_empty():
			break
		var patch: String = str(problems[0]["patch"])
		var base: String = str(problems[0]["base"])
		_low_to_high.erase(patch)
		_low_to_high.insert(_low_to_high.find(base) + 1, patch)
		moved = true
	if moved:
		changed.emit()
	return moved


func _swap(first: int, second: int) -> void:
	var held: String = _low_to_high[first]
	_low_to_high[first] = _low_to_high[second]
	_low_to_high[second] = held
	changed.emit()

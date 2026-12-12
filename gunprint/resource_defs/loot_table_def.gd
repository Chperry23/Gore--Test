@tool
class_name LootTableDef
extends Resource
## Weighted drop table for parts, gated by floor depth.
##
## Entries are plain dictionaries so a designer can add a row in the inspector
## without a new class:
## {"part": StringName, "weight": float, "min_floor": int, "max_floor": int}

@export var id: StringName = &""
@export var entries: Array[Dictionary] = []

func candidates(floor_index: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in entries:
		var low := int(entry.get("min_floor", 0))
		var high := int(entry.get("max_floor", 99))
		if floor_index >= low and floor_index <= high and float(entry.get("weight", 0.0)) > 0.0:
			out.append(entry)
	return out

## Returns an empty StringName when the table has nothing valid for this floor.
func roll(rng: RandomNumberGenerator, floor_index: int) -> StringName:
	var pool := candidates(floor_index)
	if pool.is_empty():
		return &""
	var total := 0.0
	for entry in pool:
		total += float(entry.get("weight", 0.0))
	if total <= 0.0:
		return &""
	var pick := rng.randf() * total
	for entry in pool:
		pick -= float(entry.get("weight", 0.0))
		if pick <= 0.0:
			return entry.get("part", &"")
	return pool[pool.size() - 1].get("part", &"")

func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"":
		errors.append("id is empty")
	if entries.is_empty():
		errors.append("no entries")
	for entry in entries:
		if not entry.has("part"):
			errors.append("entry without a part key")
		elif float(entry.get("weight", 0.0)) <= 0.0:
			errors.append("entry %s has non-positive weight" % str(entry.get("part")))
	return errors

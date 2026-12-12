@tool
class_name BlueprintDef
extends Resource
## The unlock record for one part.
##
## Finding a part in the dungeon is what grants its blueprint: the player can
## then print more of it. Keeping the unlock as its own resource means the
## progression layer never has to know what a part is.

@export var part_id: StringName = &""
@export var unlocked_by_default: bool = false
## Zone the blueprint is found in, for drop-table bookkeeping.
@export var zone: StringName = &"dungeon"
@export_multiline var note: String = ""

func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if part_id == &"":
		errors.append("part_id is empty")
	if zone == &"":
		errors.append("zone is empty")
	return errors

@tool
class_name RoomTemplate
extends Resource
## One authored room arrangement for a zone. The template owns the footprint,
## prop family and dressing count; the room shell still builds collision and
## doors, so a template can never create an unreachable room.

@export var id: StringName = &""
@export var display_name := "Room"
@export_range(0, 2) var zone := 0
@export var size_cells := Vector2i(12, 9)
@export_group("Dressing")
@export var prop_models: Array[String] = []
@export var prop_count_base := 3
@export var prop_count_step := 1
@export var torch_energy := 2.0
@export var torch_range := 11.0
@export var center_fill_energy := 1.1


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"":
		errors.append("room template has no id")
	if display_name.strip_edges().is_empty():
		errors.append("%s has no display name" % id)
	if zone < 0 or zone > 2:
		errors.append("%s has invalid zone %d" % [id, zone])
	if size_cells.x < 3 or size_cells.y < 3 or size_cells.x > 18 or size_cells.y > 18:
		errors.append("%s footprint %s outside 3..18" % [id, str(size_cells)])
	if prop_models.is_empty():
		errors.append("%s has no prop family" % id)
	for model in prop_models:
		if model.strip_edges().is_empty():
			errors.append("%s has an empty prop model" % id)
	if prop_count_base < 0 or prop_count_step < 0:
		errors.append("%s has a negative prop count" % id)
	if torch_energy <= 0.0 or torch_range <= 0.0 or center_fill_energy < 0.0:
		errors.append("%s has invalid lighting" % id)
	return errors

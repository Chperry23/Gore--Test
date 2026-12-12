@tool
class_name RoomDef
extends Resource
## One hand-built arena the floorplan generator can stamp.
##
## The generator only ever decides *where* a room goes. What a room contains is
## authored in its scene and described here, which keeps the level algorithm
## and the level content independent.

@export var id: StringName = &""
@export var zone: StringName = &"dungeon"
## The buildable arena scene, with its own floor/walls/props.
@export var scene: PackedScene
## Footprint in 2 m kit cells, matching the dungeon kit's real dimensions.
@export var size_cells: Vector2i = Vector2i(12, 9)
## Which sides have a doorway. Must match the scene's actual openings.
@export_flags("North:1", "East:2", "South:4", "West:8") var door_faces: int = 15
@export var tags: PackedStringArray = PackedStringArray()
@export var weight: float = 1.0
@export var is_boss: bool = false
@export_range(0, 12) var min_floor: int = 0

func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if id == &"":
		errors.append("id is empty")
	if scene == null:
		errors.append("no scene assigned")
	if size_cells.x < 1 or size_cells.y < 1:
		errors.append("size_cells must be positive")
	if door_faces == 0:
		errors.append("room has no doorways")
	if weight <= 0.0:
		errors.append("weight must be positive")
	return errors

class_name RoomTuning
extends Resource
## Room kit dimensions, spawn safety and the three-zone palette. The room
## footprint itself stays on `Room.size_cells`/`Dungeon.room_size` so the floor
## plan can override it per room; everything that describes the kit is here.

@export_group("Kit")
@export var cell_size := 2.0
@export var wall_height := 5.0

@export_group("Hub")
## Station anchors as fractions of the room: printer at x, shop mirrored at
## 1 - x, both at z. Keeping them fractional lets every room template share the
## same readable hub arrangement.
@export var hub_station_ratio := Vector2(0.30, 0.34)

@export_group("Enemy spawning")
## Enemies never spawn inside this band along any wall. Every doorway opens into
## the band, so stepping into a room cannot put the player in a spawn pocket.
@export var enemy_ring_band := 3.0
## Enemies also stay this far from each door landing. The landing is only 2.7 m
## from its wall, so the perimeter band alone is not enough breathing room.
@export var enemy_entry_clearance := 5.0
## The middle of a combat arena stays open enough to read the room without
## costing the wave its legal positions. Boss rooms use their own centre point.
@export var enemy_center_clearance := 2.5

@export_group("Zone palette")
@export var zone_floor_colors: Array[Color] = [
	Color(0.50, 0.48, 0.44),
	Color(0.33, 0.42, 0.40),
	Color(0.42, 0.30, 0.26),
]
@export var zone_wall_colors: Array[Color] = [
	Color(0.42, 0.40, 0.37),
	Color(0.27, 0.34, 0.34),
	Color(0.34, 0.24, 0.21),
]


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if cell_size <= 0.5:
		errors.append("cell_size must be greater than 0.5 m")
	if wall_height < 2.0:
		errors.append("wall_height must leave a standing doorway")
	if enemy_ring_band < 0.0 or enemy_entry_clearance < 0.0 \
			or enemy_center_clearance < 0.0:
		errors.append("enemy spawn clearances must be non-negative")
	if hub_station_ratio.x <= 0.05 or hub_station_ratio.x >= 0.45 \
			or hub_station_ratio.y <= 0.05 or hub_station_ratio.y >= 0.95:
		errors.append("hub station ratio must leave a station inside the room")
	if zone_floor_colors.size() != 3 or zone_wall_colors.size() != 3:
		errors.append("palette needs exactly three zone colours")
	return errors

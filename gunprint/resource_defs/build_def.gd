@tool
class_name BuildDef
extends Resource
## One assembled gun, stored as pure data.
##
## A build is a list of part ids plus cell positions, which is deliberately
## serialisable on its own: it can be saved, copied, shared as text, or turned
## into a workshop item later without touching scene references.

## Physical size of one grid cell, in metres. Fixed, because the art pipeline
## and the print bed both assume it.
const CELL_M := 0.05

@export var id: StringName = &"new_build"
@export var display_name: String = "Untitled build"
@export_range(4, 24) var grid_width: int = 14
@export_range(2, 12) var grid_height: int = 6

## One entry per placed part:
## {"part": StringName, "cell": Vector2i, "mirrored": bool,
##  "filament": StringName, "mount": StringName}
## `mount` is the optional socket the part was authored against. Empty means
## the assembler picks the first compatible mount pair.
@export var placements: Array[Dictionary] = []

func add(part_id: StringName, cell: Vector2i, mirrored := false, filament := &"",
		mount := &"") -> void:
	placements.append({
		"part": part_id,
		"cell": cell,
		"mirrored": mirrored,
		"filament": filament,
		"mount": mount,
	})

func clear() -> void:
	placements.clear()

func part_id_at(index: int) -> StringName:
	if index < 0 or index >= placements.size():
		return &""
	return placements[index].get("part", &"")

func cell_at(index: int) -> Vector2i:
	if index < 0 or index >= placements.size():
		return Vector2i.ZERO
	return placements[index].get("cell", Vector2i.ZERO)

func mirrored_at(index: int) -> bool:
	if index < 0 or index >= placements.size():
		return false
	return bool(placements[index].get("mirrored", false))

func filament_at(index: int) -> StringName:
	if index < 0 or index >= placements.size():
		return &""
	return placements[index].get("filament", &"")

func mount_at(index: int) -> StringName:
	if index < 0 or index >= placements.size():
		return &""
	return placements[index].get("mount", &"")

func grid_size() -> Vector2i:
	return Vector2i(grid_width, grid_height)


## A readable starting name from the parts, so a new build is never just
## "Untitled". The player can still overwrite it in the bench.
static func suggest_name(build: BuildDef, catalog: Array[PartDef]) -> String:
	if build == null:
		return "Untitled build"
	var map := {}
	for part in catalog:
		map[part.id] = part
	var caliber := ""
	var barrel_cells := 0
	var mode := "Auto"
	for entry in build.placements:
		var part: PartDef = map.get(entry.get("part", &""), null)
		if part == null:
			continue
		if part.part_class == PartDef.PartClass.BARREL:
			caliber = String(part.caliber)
			barrel_cells = part.footprint.x
		elif part.part_class == PartDef.PartClass.FIRE_CONTROL:
			mode = "Match" if String(part.id).contains("match") else "Auto"
	if caliber.is_empty():
		return "Untitled build"
	var length := "Short" if barrel_cells <= 2 else ("Long" if barrel_cells >= 4 else "Mid")
	return "%s %s %s" % [length, caliber, mode]

## Plain dictionary copy, safe to hand to JSON or a save file.
func to_dict() -> Dictionary:
	var flat: Array[Dictionary] = []
	for index in placements.size():
		var cell := cell_at(index)
		flat.append({
			"part": String(part_id_at(index)),
			"cell": [cell.x, cell.y],
			"mirrored": mirrored_at(index),
			"filament": String(filament_at(index)),
			"mount": String(mount_at(index)),
		})
	return {
		"id": String(id),
		"display_name": display_name,
		"grid": [grid_width, grid_height],
		"placements": flat,
	}

## Rebuilds a build from [method to_dict]. Returns null rather than a half-built
## gun when the data is missing or malformed, so a corrupt save falls back to a
## new run instead of loading an invalid weapon.
static func from_dict(data: Dictionary) -> BuildDef:
	if data.is_empty():
		return null
	var grid = data.get("grid", null)
	if typeof(grid) != TYPE_ARRAY or grid.size() != 2:
		return null
	var entries = data.get("placements", null)
	if typeof(entries) != TYPE_ARRAY or entries.is_empty():
		return null
	var build := BuildDef.new()
	build.id = StringName(str(data.get("id", "saved_build")))
	build.display_name = str(data.get("display_name", "Saved build"))
	build.grid_width = clampi(int(grid[0]), 4, 24)
	build.grid_height = clampi(int(grid[1]), 2, 12)
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var part_id := StringName(str(entry.get("part", "")))
		var cell = entry.get("cell", null)
		if part_id == &"" or typeof(cell) != TYPE_ARRAY or cell.size() != 2:
			continue
		build.add(part_id, Vector2i(int(cell[0]), int(cell[1])),
			bool(entry.get("mirrored", false)), StringName(str(entry.get("filament", ""))),
			StringName(str(entry.get("mount", ""))))
	if build.placements.is_empty():
		return null
	return build

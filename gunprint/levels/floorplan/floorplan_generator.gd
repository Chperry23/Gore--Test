@tool
class_name FloorplanGenerator
extends Node3D
## Isaac-shaped dungeon floorplans on a 9x8 room grid.
##
## The generation rules are static functions so they can be run headless in CI
## and unit tested without a scene. The node itself only prints the map and
## draws a preview of it in the editor.
##
## Shape taken from Isaac's floor generator: grow from the centre, refuse a
## neighbour that already touches two rooms, coin-flip most candidates, then
## place boss / super secret / treasure on dead ends in order of distance from
## the start. The shop is not a destination cell: it lives in the central hub
## with the printer (Dungeon._kind_for).

const GRID_W := 9
const GRID_H := 8

## SHOP is kept for older plans and editor maps; generation no longer emits it
## because the shop lives in the central hub with the printer.
enum Kind { EMPTY, ROOM, START, BOSS, SHOP, TREASURE, SECRET, SUPER_SECRET }

const _DIRS: Array[Vector2i] = [
	Vector2i(0, -1),
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0),
]

const _GLYPHS := {
	Kind.EMPTY: ".",
	Kind.ROOM: "#",
	Kind.START: "S",
	Kind.BOSS: "B",
	Kind.SHOP: "$",
	Kind.TREASURE: "T",
	Kind.SECRET: "?",
	Kind.SUPER_SECRET: "*",
}

const _PREVIEW_COLORS := {
	Kind.ROOM: Color(0.32, 0.34, 0.38),
	Kind.START: Color(0.3, 0.65, 0.95),
	Kind.BOSS: Color(0.85, 0.2, 0.22),
	Kind.SHOP: Color(0.95, 0.78, 0.25),
	Kind.TREASURE: Color(0.55, 0.8, 0.3),
	Kind.SECRET: Color(0.7, 0.45, 0.9),
	Kind.SUPER_SECRET: Color(0.98, 0.55, 0.9),
}

@export var seed_value: int = 1:
	set(value):
		seed_value = value
		_regenerate()

@export_range(0, 12) var depth: int = 0:
	set(value):
		depth = value
		_regenerate()

@export var draw_preview := true:
	set(value):
		draw_preview = value
		_regenerate()

@export_tool_button("Generate floorplan") var action_generate = generate_now

func _ready() -> void:
	if draw_preview:
		_regenerate()

func _regenerate() -> void:
	if not is_inside_tree():
		return
	_build_preview(generate(seed_value, depth))

func generate_now() -> void:
	var plan := generate(seed_value, depth)
	print(to_ascii(plan))
	print("[Floorplan] seed=%d depth=%d rooms=%d dead_ends=%d boss=%s" % [
		plan["seed"], plan["depth"], plan["rooms"].size(),
		plan["dead_ends"].size(), str(plan["boss"])])
	if draw_preview:
		_build_preview(plan)

static func generate(seed_value: int, depth: int = 0, target_override: int = 0) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	# Isaac's curve: a couple of rooms on floor 1, ~20 by the last floor.
	var target := target_override
	if target <= 0:
		# A starter floor needs enough normal rooms to hold actual fights; the
		# old 6-room minimum could spend every non-start room on a special,
		# leaving the player to explore a silent floor.
		target = clampi(8 + rng.randi_range(0, 1) + int(round(depth * 2.6)), 8, 22)

	var filled := {}
	var start := Vector2i(GRID_W / 2, GRID_H / 2)
	filled[start] = true
	# Isaac keeps every grown room in a pool of usable parents and picks one at
	# random each pass. A parent is only retired once it has no legal neighbour
	# left, so a failed coin flip never kills a branch outright.
	var usable: Array[Vector2i] = [start]

	while not usable.is_empty() and filled.size() < target:
		var pick := rng.randi_range(0, usable.size() - 1)
		var cell: Vector2i = usable[pick]
		var order: Array[int] = [0, 1, 2, 3]
		_shuffle(order, rng)
		var has_legal_neighbour := false
		for d in order:
			if filled.size() >= target:
				break
			var next := cell + _DIRS[d]
			if not _in_bounds(next) or filled.has(next):
				continue
			# Refuse corner-clipping: a new room may touch only its parent.
			if _filled_neighbours(next, filled) > 1:
				continue
			has_legal_neighbour = true
			if rng.randf() < 0.5:
				continue
			filled[next] = true
			usable.append(next)
		if not has_legal_neighbour:
			usable.remove_at(pick)

	if filled.size() < 2:
		# Degenerate seed: force one neighbour so the floor is playable.
		for d in [0, 1, 2, 3]:
			var next := start + _DIRS[d]
			if _in_bounds(next) and not filled.has(next):
				filled[next] = true
				break

	var distances := _distances(start, filled)
	var dead_ends: Array[Vector2i] = []
	for cell in filled.keys():
		if cell == start:
			continue
		if _filled_neighbours(cell, filled) == 1:
			dead_ends.append(cell)
	dead_ends.sort_custom(func(a, b): return distances.get(a, 0) > distances.get(b, 0))
	if dead_ends.is_empty():
		# A pure loop has no dead ends; fall back to the farthest room.
		var farthest := start
		for cell in filled.keys():
			if distances.get(cell, 0) > distances.get(farthest, 0):
				farthest = cell
		dead_ends.append(farthest)

	var kinds := {}
	for cell in filled.keys():
		kinds[cell] = Kind.ROOM
	kinds[start] = Kind.START

	var boss: Vector2i = dead_ends[0]
	kinds[boss] = Kind.BOSS
	var super_secret := Vector2i(-1, -1)
	var treasure := Vector2i(-1, -1)
	if dead_ends.size() > 1:
		super_secret = dead_ends[1]
		kinds[super_secret] = Kind.SUPER_SECRET
	if dead_ends.size() > 2:
		treasure = dead_ends[2]
	else:
		# Not enough dead ends for a dedicated treasure room: take the farthest
		# plain room instead of overwriting one that already has a role.
		for cell in filled.keys():
			if kinds.get(cell, Kind.EMPTY) != Kind.ROOM:
				continue
			if treasure == Vector2i(-1, -1) or distances.get(cell, 0) > distances.get(treasure, 0):
				treasure = cell
	if treasure != Vector2i(-1, -1) and kinds.get(treasure, Kind.EMPTY) == Kind.ROOM:
		kinds[treasure] = Kind.TREASURE
	else:
		treasure = Vector2i(-1, -1)

	# Guarantee room to fight. Two plain rooms must survive so a first floor
	# cannot be start -> treasure -> boss with no enemies on the way. Specials
	# are demoted from least to most important.
	var demotions: Array[Vector2i] = []
	if super_secret != Vector2i(-1, -1):
		demotions.append(super_secret)
	if treasure != Vector2i(-1, -1):
		demotions.append(treasure)
	for candidate in demotions:
		var plain := 0
		for cell in kinds.keys():
			if kinds[cell] == Kind.ROOM:
				plain += 1
		if plain >= 3:
			break
		if int(kinds.get(candidate, Kind.EMPTY)) == Kind.EMPTY:
			continue
		kinds[candidate] = Kind.ROOM
		if candidate == super_secret:
			super_secret = Vector2i(-1, -1)
		if candidate == treasure:
			treasure = Vector2i(-1, -1)

	var secret := _find_secret_room(filled, dead_ends)

	var max_distance := 0
	for value in distances.values():
		max_distance = maxi(max_distance, int(value))

	return {
		"seed": seed_value,
		"depth": depth,
		"target": target,
		"rooms": filled.keys(),
		"kinds": kinds,
		"start": start,
		"boss": boss,
		"treasure": treasure,
		"super_secret": super_secret,
		"secret": secret,
		"dead_ends": dead_ends,
		"distances": distances,
		"max_distance": max_distance,
	}

static func to_ascii(plan: Dictionary) -> String:
	var kinds: Dictionary = plan.get("kinds", {})
	var lines := PackedStringArray()
	for y in range(GRID_H - 1, -1, -1):
		var row := ""
		for x in GRID_W:
			var cell := Vector2i(x, y)
			if kinds.has(cell):
				row += _GLYPHS[kinds[cell]]
			else:
				row += "."
		lines.append(row)
	lines.append("legend: S start  # room  B boss  T treasure  ? secret  * super secret")
	return "\n".join(lines)

static func _in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < GRID_W and cell.y < GRID_H

static func _filled_neighbours(cell: Vector2i, filled: Dictionary) -> int:
	var count := 0
	for d in _DIRS:
		if filled.has(cell + d):
			count += 1
	return count

static func _distances(start: Vector2i, filled: Dictionary) -> Dictionary:
	var out := {start: 0}
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		for d in _DIRS:
			var next := cell + d
			if filled.has(next) and not out.has(next):
				out[next] = int(out[cell]) + 1
				queue.append(next)
	return out

## A secret room sits in an empty cell walled in by three or more rooms and
## never adjacent to a dead end (otherwise it would be an obvious doorway).
static func _find_secret_room(filled: Dictionary, dead_ends: Array[Vector2i]) -> Vector2i:
	var relaxed := Vector2i(-1, -1)
	for y in GRID_H:
		for x in GRID_W:
			var cell := Vector2i(x, y)
			if filled.has(cell):
				continue
			if _filled_neighbours(cell, filled) < 3:
				continue
			if relaxed == Vector2i(-1, -1):
				relaxed = cell
			var touches_dead_end := false
			for d in _DIRS:
				if dead_ends.has(cell + d):
					touches_dead_end = true
					break
			if not touches_dead_end:
				return cell
	return relaxed

static func _shuffle(values: Array[int], rng: RandomNumberGenerator) -> void:
	for i in range(values.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := values[i]
		values[i] = values[j]
		values[j] = swap

func _build_preview(plan: Dictionary) -> void:
	_clear_preview()
	if not is_inside_tree():
		return
	var kinds: Dictionary = plan.get("kinds", {})
	for cell in kinds.keys():
		var kind: int = kinds[cell]
		var box := BoxMesh.new()
		box.size = Vector3(1.7, 0.25, 1.7)
		var material := StandardMaterial3D.new()
		material.albedo_color = _PREVIEW_COLORS.get(kind, Color(0.4, 0.4, 0.4))
		material.roughness = 0.85
		box.material = material
		var instance := MeshInstance3D.new()
		instance.name = "%d_%d" % [cell.x, cell.y]
		instance.mesh = box
		# Rooms are 2 m on the kit grid; y is flipped so the print matches Z.
		instance.position = Vector3(cell.x * 2.0, 0.0, (GRID_H - 1 - cell.y) * 2.0)
		instance.set_meta(GunWorkbench.GEN_META, true)
		add_child(instance)

func _clear_preview() -> void:
	for child in get_children():
		if child.has_meta(GunWorkbench.GEN_META):
			remove_child(child)
			child.queue_free()

class_name RoomBlueprint
extends Resource
## An authored room: hand-placed geometry and the markers a run needs.
##
## Procedural archetypes are the default because a run needs twenty rooms; this
## is the escape hatch for the platforming rooms that deserve to be built by
## hand. Point a Room's `blueprint` at one of these and the dressing phase places
## exactly what the file says instead of composing a layout.
##
## Placements name a DungeonKit mesh, so the authored file stays a list of kit
## pieces rather than a second art pipeline. Platforms reuse PlatformKit, which
## keeps their collisions and their shell reservations identical to the
## procedural rooms: an authored slab still keeps props and enemy slots out.
##
## Example: `data/room_blueprints/authored_example.tres`.

@export var id := "authored"
## Footprint in cells. Authored rooms declare their own size, so a platforming
## room is not forced into the 12x9 combat template.
@export var size_cells := Vector2i(12, 9)

## DungeonKit meshes, each a {"mesh": String, "position": Vector3, "yaw": float}.
## Position is room-relative; y is the base height (0 on the floor, a platform
## top when the prop is raised).
## A KayKit prefab is stored as {"scene": "brazier"|"banner"|"barrel",
## "position": Vector3, "yaw": float} so the file stays data, not a scene path.
@export var placements: Array[Dictionary] = []

## Platform pieces: {"kind": "slab"|"deck"|"ramp"|"stair", "position": Vector3,
## "size": Vector2, "height": float, "run": float, "direction": Vector3}.
## `slab` is solid to the floor, `deck` is a thin walkable band with usable space
## underneath, and `size.x` is the width of a ramp or stair.
@export var platforms: Array[Dictionary] = []

## Spawn points the content phase uses instead of its own placement when filled.
## The authored room owns its encounter size: the list is used as written.
@export var enemy_spawns: Array[Vector3] = []


## Structural errors a test or an editor tool can report in one line. The room
## still builds without them, but an empty blueprint silently falls back to the
## procedural layout, which is exactly the kind of quiet failure worth catching.
const PLATFORM_KINDS := ["slab", "deck", "ramp", "stair"]
## The authored prefab set. Ids, not paths, so a blueprint cannot load an
## arbitrary scene from disk.
const KAYKIT_SCENES := ["brazier", "banner", "barrel"]
## The player route metric, enforced at save time. A 2.55 m stair head is the
## only extra top: it is the 0.15 m overshoot above a 2.4 m deck that keeps the
## capsule from stalling on the deck face.
const PLATFORM_HEIGHTS: Array[float] = [0.45, 0.9, 1.35, 2.4]
const STAIR_TOP := 2.55
const MAX_SLOPE_DEGREES := 45.0
## A 0.45 m step between tops is one jump; the player clears far more than this,
## but keep the save gate conservative so a routed room is never a leap of faith.
const ROUTE_STEP_REACH := 1.5


func validate() -> PackedStringArray:
	var errors := PackedStringArray()
	if size_cells.x <= 0 or size_cells.y <= 0:
		errors.append("blueprint %s has an empty footprint" % id)
	if placements.is_empty() and platforms.is_empty():
		errors.append("blueprint %s places nothing" % id)
	var bounds := Vector2(size_cells) * 2.0
	for entry in placements:
		var scene_id := String(entry.get("scene", ""))
		if not scene_id.is_empty() and not scene_id in KAYKIT_SCENES:
			errors.append("blueprint %s has unknown KayKit scene '%s'" % [id, scene_id])
		elif scene_id.is_empty() and String(entry.get("mesh", "")).is_empty():
			errors.append("blueprint %s has a placement with no mesh or scene" % id)
		var spot: Vector3 = entry.get("position", Vector3.ZERO)
		if spot.x < 0.0 or spot.z < 0.0 or spot.x > bounds.x or spot.z > bounds.y:
			errors.append("blueprint %s has a placement outside its footprint at %s" % [id, spot])
		if spot.y < -0.01 or spot.y > 3.0:
			errors.append("blueprint %s has a placement %.2f m up; props live between the floor and 3 m" % [id, spot.y])
		# A prop saved at floor level inside a solid slab is invisible at runtime.
		# A deck is a thin band with open space underneath, so it does not reject
		# a floor-level prop; a ramp/stair is solid and does.
		for entry_platform in platforms:
			var platform_kind := String(entry_platform.get("kind", "slab"))
			if platform_kind in ["slab", "ramp", "stair"] \
					and spot.y < float(entry_platform.get("height", 0.0)) - 0.01 \
					and _platform_rect(entry_platform).has_point(Vector2(spot.x, spot.z)):
				errors.append("blueprint %s places a prop inside the %.2f m platform at (%.1f, %.1f); raise it to the top or move it" % [id, float(entry_platform.get("height", 0.0)), spot.x, spot.z])
				break
	for entry in platforms:
		var kind_name := String(entry.get("kind", "slab"))
		if not kind_name in PLATFORM_KINDS:
			errors.append("blueprint %s has unknown platform kind '%s'" % [id, kind_name])
		var height := float(entry.get("height", 0.0))
		var top_ok := false
		for allowed in PLATFORM_HEIGHTS:
			if absf(height - allowed) <= 0.005:
				top_ok = true
				break
		if kind_name == "stair" and absf(height - STAIR_TOP) <= 0.005:
			top_ok = true
		if not top_ok:
			errors.append("blueprint %s has a platform height %.2f outside the 0.45/0.90/1.35/2.40 m metric%s" % [id, height, " (or 2.55 for a stair)" if kind_name == "stair" else ""])
		var size: Vector2 = entry.get("size", Vector2(4.0, 4.0))
		if size.x < 0.2 or size.y < 0.2:
			errors.append("blueprint %s has a platform smaller than 0.2 m" % id)
		if kind_name in ["ramp", "stair"]:
			var run := float(entry.get("run", 4.0))
			if run < 0.2:
				errors.append("blueprint %s has a %s run shorter than 0.2 m" % [id, kind_name])
			var direction: Vector3 = entry.get("direction", Vector3.FORWARD)
			if Vector2(direction.x, direction.z).length() < 0.01:
				errors.append("blueprint %s has a %s with no direction" % [id, kind_name])
			if run >= 0.2 and rad_to_deg(atan2(height, run)) > MAX_SLOPE_DEGREES:
				errors.append("blueprint %s has a %s steeper than 45 degrees" % [id, kind_name])
		var rect := _platform_rect(entry)
		if rect.position.x < -0.01 or rect.position.y < -0.01 \
				or rect.end.x > bounds.x + 0.01 or rect.end.y > bounds.y + 0.01:
			errors.append("blueprint %s has a platform outside its %dx%d m footprint" % [
				id, int(bounds.x), int(bounds.y)])
	for i in platforms.size():
		var entry: Dictionary = platforms[i]
		var kind_name := String(entry.get("kind", "slab"))
		if not kind_name in ["ramp", "stair"]:
			continue
		var base: Vector3 = entry.get("position", Vector3.ZERO)
		for j in platforms.size():
			if i == j:
				continue
			var other: Dictionary = platforms[j]
			if float(other.get("height", 0.0)) > 0.1 \
					and _platform_rect(other).has_point(Vector2(base.x, base.z)):
				errors.append("blueprint %s has a %s base inside a platform at (%.1f, %.1f)" % [id, kind_name, base.x, base.z])
				break
	errors.append_array(_route_errors(platforms))
	for spawn in enemy_spawns:
		if spawn.x < 0.0 or spawn.z < 0.0 or spawn.x > bounds.x or spawn.z > bounds.y:
			errors.append("blueprint %s has a spawn outside its footprint at %s" % [id, spawn])
			continue
		for entry in platforms:
			# 0.4 m of capsule clearance: a spawn flush with a platform edge would
			# still put the enemy's body inside the stone.
			if _platform_rect(entry).grow(0.4).has_point(Vector2(spawn.x, spawn.z)):
				errors.append("blueprint %s spawns an enemy at %s inside a platform" % [id, spawn])
				break
	return errors


## The metre footprint a platform entry occupies on the floor plane. Ramps and
## stairs are a box swept along their run, approximated by its two ends.
static func _platform_rect(entry: Dictionary) -> Rect2:
	var position: Vector3 = entry.get("position", Vector3.ZERO)
	var size: Vector2 = entry.get("size", Vector2(4.0, 4.0))
	var start := Vector2(position.x, position.z)
	if not String(entry.get("kind", "slab")) in ["ramp", "stair"]:
		return Rect2(start - size * 0.5, size)
	var direction: Vector3 = entry.get("direction", Vector3.FORWARD)
	var flat := Vector2(direction.x, direction.z).normalized()
	var end := start + flat * float(entry.get("run", 4.0))
	var half := size.x * 0.5
	var low := Vector2(minf(start.x, end.x), minf(start.y, end.y)) - Vector2(half, half)
	var high := Vector2(maxf(start.x, end.x), maxf(start.y, end.y)) + Vector2(half, half)
	return Rect2(low, high - low)


## The route metric at save time: a top above 0.45 m needs a 0.45 m step within
## ROUTE_STEP_REACH of a reached lower top, or the high end of a ramp/stair
## within 0.8 m.
## Ramps and stairs start on the floor. Deliberately coarse axis-box geometry:
## it refuses an orphan deck, not a hard jump.
func _route_errors(platforms: Array) -> PackedStringArray:
	var errors := PackedStringArray()
	var entries: Array[Dictionary] = []
	for entry in platforms:
		entries.append({
			"kind": String(entry.get("kind", "slab")),
			"height": float(entry.get("height", 0.0)),
			"rect": _platform_rect(entry),
			"position": entry.get("position", Vector3.ZERO),
			"run": float(entry.get("run", 0.0)),
			"direction": entry.get("direction", Vector3.FORWARD),
		})
	var reached: Array[bool] = []
	reached.resize(entries.size())
	reached.fill(false)
	var changed := true
	while changed:
		changed = false
		for i in entries.size():
			if reached[i]:
				continue
			var entry: Dictionary = entries[i]
			var height: float = entry["height"]
			if entry["kind"] in ["ramp", "stair"] or height <= 0.45 + 0.03:
				# A ramp/stair starts on the floor; a 0.45 m top is one jump up.
				reached[i] = true
				changed = true
				continue
			for j in entries.size():
				if not reached[j]:
					continue
				var lower: Dictionary = entries[j]
				var lower_height: float = lower["height"]
				if lower["kind"] in ["ramp", "stair"]:
					if absf(height - lower_height) > 0.16:
						continue
					if _rect_distance(entry["rect"], _high_point(lower)) <= 0.8:
						reached[i] = true
						break
				elif absf(height - lower_height - 0.45) <= 0.06 \
						and _rect_gap(entry["rect"], lower["rect"]) <= ROUTE_STEP_REACH:
					reached[i] = true
					break
			if reached[i]:
				changed = true
	for i in entries.size():
		var entry: Dictionary = entries[i]
		if entry["kind"] in ["ramp", "stair"] or reached[i]:
			continue
		var spot: Vector3 = entry["position"]
		errors.append("blueprint %s has no route to the %.2f m %s at (%.1f, %.1f); add a 0.45 m step within %.1f m or a ramp/stair within 0.8 m" % [id, entry["height"], entry["kind"], spot.x, spot.z, ROUTE_STEP_REACH])
	return errors


static func _high_point(entry: Dictionary) -> Vector2:
	var position: Vector3 = entry["position"]
	var direction: Vector3 = entry["direction"]
	var flat := Vector2(direction.x, direction.z)
	if flat.length_squared() < 0.0001:
		flat = Vector2(0.0, -1.0)
	return Vector2(position.x, position.z) + flat.normalized() * float(entry["run"])


static func _rect_gap(a: Rect2, b: Rect2) -> float:
	var dx := maxf(maxf(a.position.x - b.end.x, b.position.x - a.end.x), 0.0)
	var dy := maxf(maxf(a.position.y - b.end.y, b.position.y - a.end.y), 0.0)
	return Vector2(dx, dy).length()


static func _rect_distance(rect: Rect2, point: Vector2) -> float:
	var closest := Vector2(clampf(point.x, rect.position.x, rect.end.x),
		clampf(point.y, rect.position.y, rect.end.y))
	return closest.distance_to(point)

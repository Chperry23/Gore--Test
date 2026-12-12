@tool
class_name PlatformKit
extends RefCounted
## Walkable arena architecture: platforms, ramps and wall balconies.
##
## The player is a CharacterBody3D with no step-up logic, so a vertical face is
## a wall no matter how short it is. Every walkable surface here is therefore a
## real box with a real collider, and the heights come from the player's own
## jump metric rather than taste: the jump apex is 0.59 m (4.6 m/s against
## 18 m/s^2). 0.45 m is one press, 0.9 m is a jump from that step, 1.35 m needs
## the chain, and 2.4 m is ramp-only.
##
## The shell owns floor reservations, so a platform claims a grid of spots across
## its footprint. Prop placement and enemy packing both consult those spots, which
## is what stops a crate from spawning inside a stair run or an enemy from being
## packed into a slab.
##
## Nothing here touches the room's palette: the stone comes from the same
## DungeonMaterials factory the floor and walls use, so a platform reads as part
## of the room instead of a debug box.

const STEP_HEIGHT := 0.45
const LOW_HEIGHT := 0.9
const HIGH_HEIGHT := 1.35
const MEZZANINE_HEIGHT := 2.4
## Visible stair riser. The collider is the smooth ramp; a 0.18 m visual riser
## reads as stone at gameplay distance and keeps the step count low enough to
## stay one MultiMesh draw call.
const STEP_RISE := 0.18

## A footprint is claimed by sampling it. RoomShell rejects a candidate that sits
## within its own clearance of any reserved point, so covering the area at this
## spacing keeps even a small prop out of the middle of a slab.
const RESERVE_STEP := 1.6
const THICKNESS := 0.35
## Ramps are pitched by their own run and rise. The steepest shipped route is
## the balcony stair at 35.3 degrees, inside the player's 45-degree floor limit.

const PLATFORM_COLOR := Color(0.66, 0.62, 0.56)
const PLATFORM_ROUGHNESS := 0.88
## The walkable surface is a thin, lighter cap. Without it a platform uses the
## same zone stone as the floor around it and, in torchlight, reads as floor: the
## route is there and the player cannot see it.
const CAP_COLOR := Color(0.86, 0.81, 0.72)
const CAP_THICKNESS := 0.05


## A stone slab whose top face is `top` metres above the floor. The body origin
## is the top face so callers can place things on it without re-deriving height.
## A slab is solid down to the floor: use it for steps and daises, where the mass
## is the point. Anything you want to walk under is a deck().
static func slab(host: Node3D, shell: RoomShell, center: Vector2, size: Vector2,
		top: float, zone: int) -> StaticBody3D:
	var thickness := maxf(THICKNESS, top)
	var box := BoxMesh.new()
	box.size = Vector3(size.x, thickness, size.y)
	var body := _body(host, box, zone, "Platform")
	body.position = Vector3(center.x, top, center.y)
	# A workshop prefab builds the same preview with no room shell; it only needs
	# the visible mass, so the reservation contract is skipped rather than faked.
	if shell != null:
		shell.reserve_spot(Vector3(center.x, 0.2, center.y))
		_reserve_footprint(shell, center, size)
	return body


## A thin walkable deck at `top`: the stone is a THICKNESS band, not a solid
## block down to the floor, so the space below it stays usable cover. A 2.4 m
## mezzanine built with slab() is a wall with a walkable top.
static func deck(host: Node3D, shell: RoomShell, center: Vector2, size: Vector2,
		top: float, zone: int) -> StaticBody3D:
	var box := BoxMesh.new()
	box.size = Vector3(size.x, THICKNESS, size.y)
	var body := _body(host, box, zone, "Deck")
	body.position = Vector3(center.x, top, center.y)
	if shell != null:
		shell.reserve_spot(Vector3(center.x, 0.2, center.y))
		_reserve_footprint(shell, center, size)
	return body


## A climbable ramp rising from `base` (floor level) along `direction`. `rise` is
## the height gained and `run` the horizontal distance, so the slope angle is
## derived instead of authored twice and a 2.4 m climb stays at a walkable pitch.
##
## `visible` is false for a stair: the solid stepped mass is the stone the player
## reads, and the smooth ramp exists only as the capsule's collider. Leaving the
## ramp mesh on hid the step profile behind a smooth triangular side panel.
static func ramp(host: Node3D, shell: RoomShell, base: Vector3, direction: Vector3,
		run: float, width: float, rise: float, zone: int,
		visible := true) -> StaticBody3D:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		flat = Vector3.FORWARD
	flat = flat.normalized()
	var length := sqrt(run * run + rise * rise)
	var angle := atan2(rise, run)
	var box := BoxMesh.new()
	box.size = Vector3(width, THICKNESS, length)
	var body := _body(host, box, zone, "Ramp", visible)
	# Local +Z runs up the slope: rotate it about X by -angle, then yaw it onto
	# the approach direction.
	body.basis = Basis(Vector3.UP, atan2(flat.x, flat.z)) * Basis(Vector3.RIGHT, -angle)
	# The box's top face sits half a thickness along its normal, so the centre is
	# dropped by cos(angle)*THICKNESS/2. Without that term the ramp ends ~9 cm
	# below its stated rise and needs a jump at the top, which is exactly what a
	# ramp-only route cannot afford.
	body.position = base + flat * (run * 0.5) + Vector3(0.0, rise * 0.5 - cos(angle) * THICKNESS * 0.5, 0.0)
	if shell != null:
		_reserve_run(shell, base, flat, run, width)
	return body


## A ramp with a solid stepped mass over it. The collider stays the smooth
## slope, because a run of box steps would catch the capsule and demand step-up
## code the player does not have. The treads are therefore visual only, but they
## are solid blocks from the floor up rather than planks floating over the ramp,
## so the flight reads as stone from the side and from the deck above.
##
## The caller owns the arrival: a stair that ends flush with a raised deck is a
## wall to the capsule (its front reaches the face 0.35 m before its feet reach
## the top), so the run must top out at or above the deck. `_layout_balcony`
## tops out 0.15 m above the deck and adds a 20.6-degree bevel back down, so
## both directions are walkable.
static func stair_run(host: Node3D, shell: RoomShell, base: Vector3,
		direction: Vector3, run: float, width: float, rise: float, zone: int) -> StaticBody3D:
	var body := ramp(host, shell, base, direction, run, width, rise, zone, false)
	# Mirror ramp()'s fallback so a zero direction cannot stack the steps at the
	# base while the collider runs forward.
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001:
		flat = Vector3.FORWARD
	flat = flat.normalized()
	var steps := maxi(3, int(round(rise / STEP_RISE)))
	var step_depth := run / float(steps)
	# One unit box, scaled and placed per step. Every step touches the floor and
	# overlaps the one above it, so there is no see-through gap under a nosing
	# and the whole flight is one draw call instead of six to fourteen.
	var box := BoxMesh.new()
	box.size = Vector3(width, 1.0, step_depth)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = box
	multimesh.instance_count = steps
	var turn := Basis(Vector3.UP, atan2(flat.x, flat.z))
	for i in steps:
		var top := rise * float(i + 1) / float(steps)
		var step_centre := base + flat * (step_depth * (float(i) + 0.5)) \
			+ Vector3(0.0, top * 0.5, 0.0)
		multimesh.set_instance_transform(i, Transform3D(
			turn * Basis.from_scale(Vector3(1.0, top, 1.0)), step_centre))
	var instance := MultiMeshInstance3D.new()
	instance.name = "StairSteps"
	instance.multimesh = multimesh
	instance.material_override = _material(zone)
	host.add_child(instance)
	return body


## A balcony along one wall. `wall` is a RoomTypes.Dir; the slab is inset from
## the wall by `inset` so it does not z-fight the perimeter stones.
static func balcony(host: Node3D, shell: RoomShell, wall: int, height: float,
		depth: float, span: float, zone: int) -> StaticBody3D:
	return deck(host, shell, _wall_center(shell, wall, depth, span), _wall_size(wall, depth, span),
		height, zone)


## The visible lip on a balcony's open edge. Purely a silhouette read: no
## collider, so it can never catch a slide or a jump.
static func parapet(host: Node3D, center: Vector3, size: Vector2, zone: int) -> void:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(size.x, 0.5, size.y)
	mesh_instance.mesh = box
	mesh_instance.material_override = _material(zone)
	mesh_instance.position = center + Vector3(0.0, 0.25, 0.0)
	host.add_child(mesh_instance)


static func _wall_center(shell: RoomShell, wall: int, depth: float, span: float) -> Vector2:
	match wall:
		0:
			return Vector2(shell.width * 0.5, depth * 0.5 + 0.2)
		1:
			return Vector2(shell.width - depth * 0.5 - 0.2, shell.depth * 0.5)
		2:
			return Vector2(shell.width * 0.5, shell.depth - depth * 0.5 - 0.2)
		_:
			return Vector2(depth * 0.5 + 0.2, shell.depth * 0.5)


static func _wall_size(wall: int, depth: float, span: float) -> Vector2:
	if wall == 0 or wall == 2:
		return Vector2(span, depth)
	return Vector2(depth, span)


static func _body(host: Node3D, box: BoxMesh, zone: int, tag: String,
		visible := true) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = tag
	body.collision_layer = 1
	body.collision_mask = 0
	if visible:
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = box
		mesh_instance.material_override = _material(zone)
		# The body origin is the walkable face, so the visible stone hangs under it.
		mesh_instance.position = Vector3(0.0, -box.size.y * 0.5, 0.0)
		body.add_child(mesh_instance)
		# 5 cm cap, 2 cm proud of the collision face so it reads without changing the
		# height the player stands on (the capsule rests on the collider, not the cap).
		var cap := MeshInstance3D.new()
		var cap_box := BoxMesh.new()
		cap_box.size = Vector3(box.size.x * 0.98, CAP_THICKNESS, box.size.z * 0.98)
		cap.mesh = cap_box
		cap.material_override = DungeonMaterials.prop_material("Column", CAP_COLOR, 0.78, zone)
		cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cap.position = Vector3(0.0, 0.02 - CAP_THICKNESS * 0.5, 0.0)
		body.add_child(cap)
	var shape := CollisionShape3D.new()
	var shape_box := BoxShape3D.new()
	shape_box.size = box.size
	shape.shape = shape_box
	# The body origin is the walkable face whether or not the stone is drawn.
	shape.position = Vector3(0.0, -box.size.y * 0.5, 0.0)
	body.add_child(shape)
	host.add_child(body)
	return body


static func _material(zone: int) -> StandardMaterial3D:
	# "Column" is in DungeonMaterials.STONE_PROPS, so the slab inherits the zone's
	# wall texture. The obvious model name ("Platform") is not, and falls back to
	# the wood texture: that is why the first build's platforms read as dark beams.
	return DungeonMaterials.prop_material("Column", PLATFORM_COLOR,
		PLATFORM_ROUGHNESS, zone)


## Claim the area under a slab. RoomShell's clearance is a point-to-point test, so
## a coarse grid is enough to keep props and enemy slots out of the footprint
## without touching its placement code.
static func _reserve_footprint(shell: RoomShell, center: Vector2, size: Vector2) -> void:
	if shell == null:
		return
	var nx := maxi(1, ceili(size.x / RESERVE_STEP))
	var nz := maxi(1, ceili(size.y / RESERVE_STEP))
	for ix in nx:
		for iz in nz:
			var x := center.x - size.x * 0.5 + size.x * (float(ix) + 0.5) / float(nx)
			var z := center.y - size.y * 0.5 + size.y * (float(iz) + 0.5) / float(nz)
			shell.reserve_spot(Vector3(x, 0.2, z))


## A ramp is a diagonal footprint. Sampling along its run on both edges covers
## the area without inventing a polygon test.
static func _reserve_run(shell: RoomShell, base: Vector3, flat: Vector3, run: float,
		width: float) -> void:
	if shell == null:
		return
	var side := Vector3(-flat.z, 0.0, flat.x)
	var samples := maxi(2, ceili(run / RESERVE_STEP))
	for i in samples + 1:
		var t := float(i) / float(samples)
		for edge: float in [-0.5, 0.5]:
			var point: Vector3 = base + flat * (run * t) + side * (width * edge)
			shell.reserve_spot(Vector3(point.x, 0.2, point.z))

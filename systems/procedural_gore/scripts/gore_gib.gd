class_name GoreGib
extends RigidBody3D

## Physics chunk generated from the character's actual skinned geometry.

## Emitted once on the first contact with world geometry. The dummy connects
## this to its landing-splat handler and binds the current life stamp.
signal landed(position: Vector3, normal: Vector3, splat_size: float)

## Emitted while a large gib is flying above a surface. The dummy binds the
## same life stamp as `landed`, so a reset cannot accept a stale trail mark.
signal trail_mark(position: Vector3, normal: Vector3, splat_size: float)

@export var lifetime_seconds: float = 30.0
@export var splat_size: float = 0.45
@export var trail_enabled: bool = false
@export_range(0.05, 1.0, 0.01) var trail_interval: float = 0.15
@export_range(0, 12, 1) var max_trail_marks: int = 4
@export_range(0.05, 2.0, 0.01) var trail_distance: float = 0.9
@export_range(0.08, 0.8, 0.01) var trail_size: float = 0.22
## Set by the spawner from the run RNG before the node enters the tree. A
## negative value falls back to entropy for a gib created outside the gore path.
@export var trail_phase: float = -1.0
## Held in the chest cavity. A seated organ follows the spine and does not
## take bullet hits until a later shot or a blast pulls it free.
var seated := false
var gore_owner: GoreDummy
## Elbow or knee half. Layer 4 is every meat chip; this bit is the only gib
## layer the projectile adds on top of the gun mask, so a round does not stick
## in a chip. Godot 4.7 has no break force, so the second shot frees the hinge.
const CHAIN_LAYER := 32
var chain_body := false
var chain_hinge: HingeJoint3D
var chain_partner: GoreGib

## A gib may never be drawn inside the floor. Godot's solver resolves a deep
## impact penetration on the *next* step, which is one rendered frame of a chunk
## visibly under the floor at 7 m/s (measured -0.075 m before this clamp). The
## clamp works one step ahead instead: the downward speed is limited to the
## distance still left to the floor, so the body arrives at the surface and stops
## there. It is per gib, so the player and the ragdoll keep their own contact
## response and their floor contact is untouched.
const FLOOR_LIMIT := -0.004
## A nearly still body this close to the surface is placed on the limit instead of
## hanging the last few millimetres above it, so it contacts one frame earlier.
const FLOOR_SNAP := 0.02
## Lowest points of this gib's own convex hull, cached in body space. A convex
## hull contains the drawn skin, so holding the hull out of the floor holds the
## rendered mesh out too.
## Lets the verification harness build the same gibs with the clamp off, so the
## before/after numbers come from one build instead of two.
static var floor_clamp_default := true
var _floor_clamp := true
var _hull_points := PackedVector3Array()
var _hull_sphere := -1.0
var _age: float = 0.0
var _splatted := false
var _trail_timer := 0.0
var _trail_marks := 0


## World-space hull samples used by the spawn-containment check. The convex
## shape is the collision boundary and contains the drawn mesh, so a clearance
## measured on these points covers the visible piece.
func get_hull_world_points() -> PackedVector3Array:
	var out := PackedVector3Array()
	if _hull_points.size() >= 4:
		for point in _hull_points:
			out.append(global_transform * point)
	elif _hull_sphere > 0.0:
		for axis in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.FORWARD, Vector3.BACK]:
			out.append(global_transform * (axis * _hull_sphere))
	else:
		out.append(global_position)
	return out


func _ready() -> void:
	if seated:
		collision_layer = 0
		collision_mask = 0
		freeze = true
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		gravity_scale = 0.0
	elif chain_body:
		collision_layer = CHAIN_LAYER
		collision_mask = 1 | CHAIN_LAYER
	else:
		collision_layer = 4
		# Gibs collide with the room and other gibs, but not with the ragdoll they
		# came from; otherwise a severed head can get wedged on the neck stump.
		collision_mask = 1 | 4
	contact_monitor = true
	max_contacts_reported = 2
	# Continuous CD is required: a 3.5 cm sliver leaves at up to 8 m/s, which is
	# 13 cm per physics step, and a burst run without CCD put chunks 4.4 m under
	# the floor. Thin shapes do jitter against the floor with CCD on, but the
	# settle ramp's declining ceiling now removes that spin without a snap, so
	# CCD stays on for the tunnelling guard it is.
	continuous_cd = true
	linear_damp = 0.18
	angular_damp = 0.6
	if physics_material_override == null:
		var material := PhysicsMaterial.new()
		material.friction = 0.92
		material.bounce = 0.04
		physics_material_override = material
	_trail_timer = trail_phase if trail_phase >= 0.0 else randf_range(0.0, trail_interval)
	_floor_clamp = floor_clamp_default
	for child in get_children():
		var collision := child as CollisionShape3D
		if collision == null or collision.shape == null:
			continue
		if collision.shape is ConvexPolygonShape3D:
			_hull_points = (collision.shape as ConvexPolygonShape3D).points
		elif collision.shape is SphereShape3D:
			_hull_sphere = (collision.shape as SphereShape3D).radius


## A bullet hit on a chain half. Chips and seated meshes ignore it. The hinge
## is freed here because Joint3D has no break-force property.
func receive_shot(
	hit_position: Vector3, hit_normal: Vector3, direction: Vector3, damage: float
) -> void:
	if seated or not chain_body:
		return
	break_hinge(hit_position, hit_normal, direction, damage)


## Drops the elbow or knee and sends this half off at the sever launch, never
## faster than the push cap. Blood is an impact puff, not a sever burst.
func break_hinge(
	hit_position: Vector3, hit_normal: Vector3, direction: Vector3, damage: float
) -> void:
	if chain_hinge == null or not is_instance_valid(chain_hinge):
		return
	if gore_owner == null or not is_instance_valid(gore_owner):
		return
	var hinge := chain_hinge
	chain_hinge = null
	if chain_partner != null and is_instance_valid(chain_partner):
		chain_partner.chain_hinge = null
		chain_partner.chain_partner = null
	chain_partner = null
	hinge.queue_free()
	var shot := direction
	if shot.length_squared() < 0.000001:
		shot = Vector3.FORWARD
	shot = shot.normalized()
	var speed := minf(gore_owner.sever_launch_speed(), gore_owner.max_push_speed)
	linear_velocity = shot * speed
	var spin := shot.cross(Vector3.UP)
	if spin.length_squared() < 0.0001:
		spin = Vector3.RIGHT
	var spin_cap := gore_owner.max_push_spin
	angular_velocity = spin.normalized() * minf(1.2, spin_cap)
	sleeping = false
	if gore_owner.blood:
		gore_owner.blood.spawn_impact(hit_position, hit_normal, shot, damage, false, true)


## Leave the cavity at a short speed. This is a pull, not a launch.
func pull_free(velocity: Vector3) -> void:
	seated = false
	freeze = false
	gravity_scale = 1.0
	collision_layer = 4
	collision_mask = 1 | 4
	linear_velocity = velocity
	angular_velocity = Vector3(0.25, 0.1, 0.2)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= lifetime_seconds:
		queue_free()
		return
	_tick_blood_trail(delta)


## Keeps the hull (and therefore the drawn skin) out of the floor. Two cases:
## a body already under the limit is lifted out on this step, and a body that is
## about to reach the floor has its downward speed capped to the gap that is left,
## so it cannot pass the limit even on the frame of a 7 m/s impact.
func _clamp_to_floor(state: PhysicsDirectBodyState3D) -> void:
	if not _floor_clamp:
		return
	var transform := state.transform
	var lowest := transform.origin.y
	if _hull_points.size() >= 4:
		lowest = GoreMath.lowest_convex_points(_hull_points, transform)
	elif _hull_sphere > 0.0:
		lowest = GoreMath.lowest_sphere(transform.origin, _hull_sphere)
	else:
		return
	var gap := lowest - FLOOR_LIMIT
	if gap < 0.0:
		transform.origin.y -= gap
		state.transform = transform
		if state.linear_velocity.y < 0.0:
			state.linear_velocity = Vector3(
				state.linear_velocity.x, 0.0, state.linear_velocity.z
			)
		return
	if state.linear_velocity.y >= 0.0:
		if gap <= FLOOR_SNAP and state.linear_velocity.length() < 0.25:
			# Place it on the limit, but only when that is a real move: writing the
			# transform every frame keeps a resting body awake and delays the settle.
			if gap > 0.0002:
				transform.origin.y -= gap
				state.transform = transform
		return
	var step := maxf(state.step, 0.0001)
	var allowed := gap / step
	if -state.linear_velocity.y > allowed:
		state.linear_velocity = Vector3(
			state.linear_velocity.x, -allowed, state.linear_velocity.z
		)
		if gap <= 0.0005 and state.linear_velocity.length() < 0.12:
			state.linear_velocity = Vector3(
				state.linear_velocity.x, 0.0, state.linear_velocity.z
			)


func _tick_blood_trail(delta: float) -> void:
	if not trail_enabled or _trail_marks >= max_trail_marks:
		return
	_trail_timer -= delta
	if _trail_timer > 0.0:
		return
	if linear_velocity.length_squared() < 0.36:
		return
	var world := get_world_3d()
	if world == null:
		return
	_trail_timer = trail_interval
	var start := global_position + Vector3.UP * 0.05
	var end := global_position - Vector3.UP * trail_distance
	var hit := world.direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(start, end, 1)
	)
	if hit.is_empty():
		return
	if hit["position"].distance_to(global_position) < 0.03:
		return
	trail_mark.emit(hit["position"], hit["normal"], trail_size)
	_trail_marks += 1


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	_clamp_to_floor(state)
	if _splatted:
		return
	for contact_idx in state.get_contact_count():
		var collider := state.get_contact_collider_object(contact_idx)
		if not (collider is PhysicsBody3D):
			continue
		var body := collider as PhysicsBody3D
		# Only leave marks on world geometry, not on another flying gib.
		if (body.collision_layer & 1) == 0:
			continue
		# Godot 4.7's getter name says "local", but issue #10678 and a
		# 45-degree floor test show it returns global coordinates. Use the
		# actual contact normal instead of deriving one from the body centre:
		# that keeps landing splats flat on walls and edges, not just floors.
		var world_contact: Vector3 = state.get_contact_collider_position(contact_idx)
		var normal := state.get_contact_local_normal(contact_idx).normalized()
		if normal.length_squared() < 0.01:
			normal = (global_position - world_contact).normalized()
		if normal.length_squared() < 0.01:
			normal = Vector3.UP
		# Adding nodes during physics integration is unsafe. The receiver
		# defers its work; the signal also keeps the dependency explicit.
		landed.emit(world_contact, normal, splat_size)
		_splatted = true
		break

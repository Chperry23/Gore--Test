class_name GoreBone
extends RigidBody3D

## Generated ragdoll body. The owning GoreDummy is set when the bone is built so
## a weapon can report a hit without knowing any scene paths.
##
## This is a plain RigidBody3D, not a PhysicalBone3D. Godot 4's physical-bone
## path does not support scaled skeletons (godotengine/godot#52971, #95679,
## #101823): PhysicalBoneSimulator3D divides the skeleton's global scale back out
## of every body, so the capsules stop meeting at their joints and the ragdoll
## comes apart. This rig's armature is scaled about 22 times in the imported
## model, which is exactly that case. The bodies are therefore built in world
## space and GoreDummy writes the pose back into the skeleton itself.
##
## A per-joint motor (a torque pulling each joint back toward the pose it was
## built in) was prototyped here for extra rigidity. It reduced folding slightly
## but fed energy into the solver: runs ended with limbs metres apart and the
## skin stretched between them. Rigidity comes from the cone envelope, the joint
## bias/softness and angular damping instead, none of which can inject energy.

var gore_owner: GoreDummy

## Bone this body represents. Named like PhysicalBone3D's property so weapons
## can treat a ragdoll body the same way they treat a physical bone.
var bone_name: StringName = &""

## Transform from this body's frame to the bone's skeleton-space pose, captured
## when the body was built. A capsule is oriented along its bone, which is not
## the bone's rest basis, so the bone pose cannot be read back off the body
## alone; this offset is what makes the writeback exact.
var bone_offset := Transform3D()

## Ragdoll bodies rested 6-10 mm under y = 0, which is Godot's own contact
## penetration (`contact_max_allowed_penetration`, 0.01 m), and one 4 m/s impact
## frame put the hips 4.89 cm under it, which reads as sinking through the world.
## Only a genuine impact is caught: while a body falls faster than FLOOR_IMPACT its
## downward speed is limited to the gap left to the limit, so the hit arrives at the
## surface instead of passing it. A slower fall - the whole settle, and every
## resting contact - is left alone, because braking those steals the friction
## impulse that stops the pile (measured: braking every approach cost the bare
## burst 32 settle frames, 143 -> 175).
const FLOOR_LIMIT := -0.010
const FLOOR_IMPACT := 1.0
var _capsule_local := Transform3D()
var _capsule_half := 0.0
var _capsule_radius := 0.0
var _capsule_ready := false


func _ready() -> void:
	if physics_material_override == null:
		# A dead limb that slides away when it touches the floor reads as ice.
		# High friction and no bounce keep the body where it lands; the settle
		# contract is unaffected because this only changes sliding contact.
		var material := PhysicsMaterial.new()
		material.friction = 0.90
		material.bounce = 0.0
		physics_material_override = material


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	_clamp_to_floor(state)


## The collision shape is added after this body enters the tree, so it is cached
## on the first integration step instead of in _ready.
func _ensure_capsule() -> bool:
	if _capsule_ready:
		return _capsule_radius > 0.0
	_capsule_ready = true
	var shape := get_child(0) as CollisionShape3D
	if shape == null or shape.shape == null:
		return false
	_capsule_local = shape.transform
	if shape.shape is SphereShape3D:
		_capsule_radius = (shape.shape as SphereShape3D).radius
	elif shape.shape is CapsuleShape3D:
		var capsule := shape.shape as CapsuleShape3D
		_capsule_radius = capsule.radius
		_capsule_half = maxf(capsule.height * 0.5 - capsule.radius, 0.0)
	return _capsule_radius > 0.0


## (top, bottom, radius) of this body's capsule for a given body transform.
func _capsule_segment(at: Transform3D) -> Array:
	var world := at * _capsule_local
	return [
		world * Vector3(0.0, _capsule_half, 0.0),
		world * Vector3(0.0, -_capsule_half, 0.0),
		_capsule_radius,
	]


func _clamp_to_floor(state: PhysicsDirectBodyState3D) -> void:
	if not _ensure_capsule():
		return
	var segment := _capsule_segment(state.transform)
	var lowest := minf(segment[0].y, segment[1].y) - _capsule_radius
	var gap := lowest - FLOOR_LIMIT
	if gap < 0.0:
		# A joint correction can push a body past the limit; put it back.
		var transform := state.transform
		transform.origin.y -= gap
		state.transform = transform
		if state.linear_velocity.y < 0.0:
			state.linear_velocity = Vector3(
				state.linear_velocity.x, 0.0, state.linear_velocity.z
			)
		return
	var speed := -state.linear_velocity.y
	if speed <= FLOOR_IMPACT:
		return
	var allowed := gap / maxf(state.step, 0.0001)
	if speed > allowed:
		state.linear_velocity = Vector3(
			state.linear_velocity.x, -allowed, state.linear_velocity.z
		)


## Sampled closest points between two capsules: [gap, axis from b to a].
func _closest_gap(a: Array, b: Array) -> Array:
	var best := INF
	var point_a: Vector3 = a[0]
	var point_b: Vector3 = b[0]
	for i in 5:
		var pa := (a[0] as Vector3).lerp(a[1], float(i) / 4.0)
		for j in 5:
			var pb := (b[0] as Vector3).lerp(b[1], float(j) / 4.0)
			var distance := pa.distance_to(pb)
			if distance < best:
				best = distance
				point_a = pa
				point_b = pb
	var axis := point_a - point_b
	if axis.length_squared() < 0.000001:
		axis = Vector3.UP
	return [best - float(a[2]) - float(b[2]), axis.normalized()]

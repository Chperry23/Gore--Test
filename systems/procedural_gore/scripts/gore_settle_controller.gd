class_name GoreSettleController
extends RefCounted

## Owns the settle ramp, sleep hold and burst-window contact penetration.
## The facade supplies the rig and exposed tuning; this controller never adds
## another world or touches input.

const RAGDOLL_PENETRATION := 0.004
const RAGDOLL_PENETRATION_WINDOW := 6.0
const PENETRATION_PARAM := (
	PhysicsServer3D.SpaceParameter.SPACE_PARAM_CONTACT_MAX_ALLOWED_PENETRATION
)

var _world_owner: Node3D
var _physical_bones: Callable
var _ragdoll_joints: Callable
var _debris_root: Node3D
var _ragdoll_active: Callable
var _config: GoreSettleConfig
var _space_penetration := -1.0
var _penetration_window := 0.0
var _space_rid: RID
var _settle_quiet := 0.0
var _settle_ramp := 0.0
var _settle_hold := 0.0
var _settle_locked := false
var _settle_jolt := 0.0
var _settle_lock_time := -1.0
var _settle_base_damp: Dictionary = {}
var _settle_base_joints: Dictionary = {}


func _init(
	world_owner: Node3D,
	physical_bones: Callable,
	ragdoll_joints: Callable,
	debris_root: Node3D,
	ragdoll_active: Callable,
	config: GoreSettleConfig
) -> void:
	_world_owner = world_owner
	_physical_bones = physical_bones
	_ragdoll_joints = ragdoll_joints
	_debris_root = debris_root
	_ragdoll_active = ragdoll_active
	_config = config


func update(delta: float) -> void:
	_tick_ragdoll_penetration(delta)
	_clamp_ragdoll_motion()
	_update_settle(delta)


func reset_state() -> void:
	_reset_settle_state()


func restore_settings() -> void:
	_restore_settle_settings()


func release_lock() -> void:
	_release_settle_lock()


func begin_penetration() -> void:
	_begin_ragdoll_penetration()


func end_penetration() -> void:
	_end_ragdoll_penetration()


func is_settled() -> bool:
	return _settle_locked


## Hold the ragdoll bodies to a 4 mm contact depth while the burst is live, then
## hand the space back its own setting.
func _begin_ragdoll_penetration() -> void:
	if _space_penetration >= 0.0:
		# Already holding the space: just keep the window open.
		_penetration_window = RAGDOLL_PENETRATION_WINDOW
		return
	if not _world_owner.is_inside_tree():
		return
	var space := _world_owner.get_world_3d().space
	var current := float(
		PhysicsServer3D.space_get_param(space, PENETRATION_PARAM)
	)
	if current <= RAGDOLL_PENETRATION:
		# Somebody else already runs tighter (the gibs' own pass, a project
		# setting): nothing to hold, so nothing to record and hand back.
		return
	_space_rid = space
	_space_penetration = current
	PhysicsServer3D.space_set_param(space, PENETRATION_PARAM, RAGDOLL_PENETRATION)
	_penetration_window = RAGDOLL_PENETRATION_WINDOW


func _tick_ragdoll_penetration(delta: float) -> void:
	if _penetration_window <= 0.0:
		return
	_penetration_window -= delta
	if _penetration_window <= 0.0:
		_end_ragdoll_penetration()


func _end_ragdoll_penetration() -> void:
	var previous := _space_penetration
	_space_penetration = -1.0
	_penetration_window = 0.0
	if previous < 0.0:
		return
	if not _world_owner.is_inside_tree():
		# Leaving the tree: restore only if the space is still the one we wrote, so
		# a scene change cannot hand a stale value to a different world.
		if _space_rid.is_valid():
			_restore_space_penetration(_space_rid, previous)
		_space_rid = RID()
		return
	_restore_space_penetration(_world_owner.get_world_3d().space, previous)
	_space_rid = RID()


## Another dummy, or the game, may have set its own allowance since this dummy
## wrote one; only hand the space back when it is still ours to hand back.
func _restore_space_penetration(space: RID, previous: float) -> void:
	if not space.is_valid():
		return
	if not is_equal_approx(
		float(PhysicsServer3D.space_get_param(space, PENETRATION_PARAM)),
		RAGDOLL_PENETRATION
	):
		return
	PhysicsServer3D.space_set_param(space, PENETRATION_PARAM, previous)


## The ragdoll plus every live gib. A chunk that keeps turning on the floor is
## the same tell as a corpse that keeps turning.
func _settle_ragdoll() -> Array:
	var out: Array = []
	for entry in _physical_bones.call().values():
		var body := entry as RigidBody3D
		if body != null and is_instance_valid(body):
			out.append(body)
	return out


func _settle_bodies() -> Array:
	var out := _settle_ragdoll()
	if _debris_root != null:
		for child in _debris_root.get_children():
			if child is GoreGib and not child.is_queued_for_deletion():
				out.append(child)
	return out


func _settle_motion(bodies: Array) -> Vector2:
	var fastest := 0.0
	var fastest_spin := 0.0
	for entry in bodies:
		var body := entry as RigidBody3D
		if body == null or not is_instance_valid(body) or body.sleeping:
			continue
		fastest = maxf(fastest, body.linear_velocity.length())
		fastest_spin = maxf(fastest_spin, body.angular_velocity.length())
	return Vector2(fastest, fastest_spin)


func _reset_settle_state() -> void:
	_settle_quiet = 0.0
	_settle_ramp = 0.0
	_settle_hold = 0.0
	_settle_locked = false
	_settle_jolt = 0.0
	_settle_lock_time = -1.0
	_settle_base_damp.clear()
	_settle_base_joints.clear()


func _restore_settle_settings() -> void:
	for entry in _settle_bodies():
		var body := entry as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		var base: Vector2 = _settle_base_damp.get(body.get_instance_id(), Vector2(-1.0, -1.0))
		if base.x >= 0.0:
			body.linear_damp = base.x
			body.angular_damp = base.y
	for key in _settle_base_joints:
		var joint := _ragdoll_joints.call().get(key) as Joint3D
		if joint == null or not is_instance_valid(joint):
			continue
		var base: Vector2 = _settle_base_joints[key]
		_set_joint_restraint(joint, base, 0.0)
	_settle_base_damp.clear()
	_settle_base_joints.clear()


## Settle reads one pair of numbers per joint: the cone's bias/softness, or the
## hinge's angular-limit bias. Hinge softness is deprecated in Godot 4.7, so the
## second slot is zero and nothing writes it.
func _joint_restraint(joint: Joint3D) -> Vector2:
	if joint is ConeTwistJoint3D:
		var cone := joint as ConeTwistJoint3D
		return Vector2(cone.bias, cone.softness)
	if joint is HingeJoint3D:
		return Vector2(float(joint.get("angular_limit/bias")), 0.0)
	return Vector2.ZERO


## `blend` 0 restores the built joint; 1 is the settle target. A hinge only has
## the angular-limit bias to relax; its limit stays enabled so the anatomical
## stop cannot be crossed just because the body is finishing its settle.
func _set_joint_restraint(joint: Joint3D, base: Vector2, blend: float) -> void:
	if joint is ConeTwistJoint3D:
		var cone := joint as ConeTwistJoint3D
		cone.bias = lerpf(base.x, _config.joint_bias, blend)
		cone.softness = lerpf(base.y, 1.0, blend)
	elif joint is HingeJoint3D:
		joint.set("angular_limit/bias", lerpf(base.x, _config.joint_bias, blend))


## Any new harm ends the hold: the bodies wake, the damp/joint blend is put back
## and the quiet timer starts over, so a second collapse settles the same way.
func _release_settle_lock() -> void:
	if not _settle_locked and _settle_ramp <= 0.0:
		return
	_restore_settle_settings()
	for entry in _settle_bodies():
		var body := entry as RigidBody3D
		if body != null and is_instance_valid(body):
			body.sleeping = false
	_settle_quiet = 0.0
	_settle_ramp = 0.0
	_settle_hold = 0.0
	_settle_locked = false


func _update_settle(delta: float) -> void:
	if not _config.enabled or not _ragdoll_active.call():
		return
	var ragdoll := _settle_ragdoll()
	if ragdoll.is_empty():
		return
	# The corpse decides when the ramp starts: a gib that is still tumbling must
	# not hold a body that has already stopped awake.
	var motion := _settle_motion(ragdoll)
	if _settle_locked:
		# A collision or an impulse can wake a body. When that happens the hold is
		# over and the ramp has to run again from the real motion.
		if motion.x > _config.speed_threshold or motion.y > _config.spin_threshold:
			_release_settle_lock()
		return
	if _settle_ramp > 0.0:
		_advance_settle_ramp(delta)
		return
	if motion.x <= _config.speed_threshold and motion.y <= _config.spin_threshold:
		_settle_quiet += delta
		if _settle_quiet >= _config.quiet_seconds:
			_begin_settle_ramp(delta)
	else:
		_settle_quiet = 0.0


func _begin_settle_ramp(delta: float) -> void:
	for entry in _settle_bodies():
		var body := entry as RigidBody3D
		if body != null and is_instance_valid(body):
			_settle_base_damp[body.get_instance_id()] = Vector2(
				body.linear_damp, body.angular_damp
			)
	for key in _ragdoll_joints.call():
		var joint := _ragdoll_joints.call()[key] as Joint3D
		if joint != null and is_instance_valid(joint):
			_settle_base_joints[key] = _joint_restraint(joint)
	_settle_ramp = 0.0001
	_settle_hold = 0.0
	_advance_settle_ramp(delta)


## The last motion is removed in one continuous curve: damping rises, the joints
## stop correcting and the remaining velocity is scaled by the same eased value.
## Nothing is ever zeroed while it is still visible; the hold only happens once
## the ramp has taken every tracked body to millimetres per second.
func _advance_settle_ramp(delta: float) -> void:
	var bodies := _settle_bodies()
	_settle_ramp += delta
	var t := clampf(_settle_ramp / maxf(_config.ramp_seconds, 0.01), 0.0, 1.0)
	var eased := t * t * (3.0 - 2.0 * t)
	var decay := exp(-_config.decay_rate * eased * delta)
	for entry in bodies:
		var body := entry as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		var base: Vector2 = _settle_base_damp.get(body.get_instance_id(), Vector2(0.0, 0.0))
		body.linear_damp = base.x + _config.damp_peak * eased
		body.angular_damp = base.y + _config.damp_peak * eased
		if body.sleeping:
			continue
		body.linear_velocity *= decay
		body.angular_velocity *= decay
		# A contact the solver keeps kicking ignores damping. Cap the spin on the
		# same ramp, so the hold has nothing left to snap.
		var spin_ceiling := _config.spin_ceiling * (1.0 - eased)
		var spin_now := body.angular_velocity.length()
		if spin_now > spin_ceiling:
			body.angular_velocity = body.angular_velocity / spin_now * spin_ceiling
		var speed_ceiling := _config.speed_ceiling * (1.0 - eased)
		var speed_now := body.linear_velocity.length()
		if speed_now > speed_ceiling:
			body.linear_velocity = body.linear_velocity / speed_now * speed_ceiling
	for key in _settle_base_joints:
		var joint := _ragdoll_joints.call().get(key) as Joint3D
		if joint == null or not is_instance_valid(joint):
			continue
		var base: Vector2 = _settle_base_joints[key]
		_set_joint_restraint(joint, base, eased)
	if t < 1.0:
		return
	_settle_hold += delta
	# Every tracked body has to be still, not just the corpse: a flat chunk the
	# contact solver keeps spinning reads as clearly as a twitching arm.
	var motion := _settle_motion(bodies)
	var still := motion.x <= _config.sleep_speed and motion.y <= _config.sleep_spin
	if still or _settle_hold >= _config.hold_seconds:
		_hold_settle(bodies)


func _hold_settle(bodies: Array) -> void:
	var motion := _settle_motion(bodies)
	_settle_jolt = maxf(motion.x, motion.y)
	for entry in bodies:
		var body := entry as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		# A chunk still in the air is not part of a settled pile. Sleeping it would
		# freeze it mid-flight, so it keeps flying and sleeps on its own once it
		# lands; the ramp has already bled its motion down with the rest.
		if _settle_lowest(body) > _config.airborne_height:
			continue
		# Zeroed first, then slept: the ramp has already taken the speed under two
		# centimetres per second, so no frame shows a snap.
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.sleeping = true
	_settle_locked = true
	_settle_ramp = 0.0
	_settle_hold = 0.0


## Lowest point of a body's collision hull in world space: separates a chunk on
## the floor from one still in the air.
func _settle_lowest(body: RigidBody3D) -> float:
	var lowest := body.global_position.y
	for child in body.get_children():
		var collision := child as CollisionShape3D
		if collision == null or collision.shape == null:
			continue
		var shape := collision.shape
		if shape is ConvexPolygonShape3D:
			lowest = minf(
				lowest,
				GoreMath.lowest_convex_points(
					(shape as ConvexPolygonShape3D).points, collision.global_transform
				)
			)
		elif shape is SphereShape3D:
			lowest = minf(
				lowest, GoreMath.lowest_sphere(
					collision.global_position, (shape as SphereShape3D).radius
				)
			)
		elif shape is BoxShape3D:
			var box := shape as BoxShape3D
			lowest = minf(
				lowest, GoreMath.lowest_box(collision.global_position, box.size)
			)
	return lowest


## Caps motion on the tick after a push, never in the same call: writing
## velocity after `apply_impulse` would discard the push. One common scale keeps
## the joints from fighting a velocity mismatch.
func _clamp_ragdoll_motion() -> void:
	if _physical_bones.call().is_empty():
		return
	var fastest := 0.0
	var fastest_spin := 0.0
	for entry in _physical_bones.call().values():
		var body := entry as GoreBone
		if body == null or not is_instance_valid(body):
			continue
		fastest = maxf(fastest, body.linear_velocity.length())
		fastest_spin = maxf(fastest_spin, body.angular_velocity.length())
	var scale := 1.0
	if _config.max_push_speed > 0.0 and fastest > _config.max_push_speed:
		scale = minf(scale, _config.max_push_speed / fastest)
	if _config.max_push_spin > 0.0 and fastest_spin > _config.max_push_spin:
		scale = minf(scale, _config.max_push_spin / fastest_spin)
	if scale >= 1.0:
		return
	for entry in _physical_bones.call().values():
		var body := entry as GoreBone
		if body == null or not is_instance_valid(body):
			continue
		body.linear_velocity *= scale
		body.angular_velocity *= scale


## Gib launch speed for a sever. The old gib path multiplied a raw impulse by
## 0.3, so the same number meant a different speed for every caller; this is in
## metres per second.

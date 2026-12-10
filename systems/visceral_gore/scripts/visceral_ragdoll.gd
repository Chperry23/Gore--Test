class_name VisceralRagdoll
extends Node3D

## Bone-rigid 13-body Jolt ragdoll + standing bone-tracked hitbox controller.
##
## Key improvements:
##   - True anatomical per-axis Generic6DOFJoint3D limits in each Mixamo bone's
##     local frame (1-axis hinged knees & elbows, braced ribcage/thoracic spine,
##     natural hip/shoulder/neck ranges) offset cleanly from the kill pose!
##   - Rigid bone-length skeletal reconstruction in `sync_to_skeleton()` using
##     `get_global_transform_interpolated()`: ONLY root bones (`Hips`, plus
##     `Spine1` when bisected) take translation from physics; EVERY child bone
##     preserves its exact anatomical bone length forever (ZERO rubber stretch,
##     ZERO boneless collapse, silky 120Hz/144Hz/240Hz interpolated motion!).
##   - Smooth half-slerp on `Neck`, `LeftShoulder`, and `RightShoulder` so
##     collars & shoulders drape naturally instead of pinching.
##   - 1-physics-step deferred hitbox disable so multi-pellet shotgun blasts
##     firing on the kill frame NEVER slip through broadphase handoff.

const HITBOX_LAYER := 16
const RAGDOLL_LAYER := 2
const WORLD_LAYER := 1

## Anatomical bone spec:
## [bone_short, child_short, parent_short, zone, radius, default_len, mass,
##  x_min_deg, x_max_deg, y_min_deg, y_max_deg, z_min_deg, z_max_deg]
## Angles are in each bone's true Mixamo local rest frame (verified against Guard.fbx).
const BONE_SPECS := [
	["Hips", "Spine", "", &"lower_torso", 0.118, 0.14, 12.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
	["Spine", "Spine1", "Hips", &"lower_torso", 0.110, 0.13, 9.0, -16.0, 24.0, -14.0, 14.0, -14.0, 14.0],
	["Spine1", "Spine2", "Spine", &"upper_torso", 0.122, 0.15, 11.0, -10.0, 14.0, -10.0, 10.0, -10.0, 10.0],
	["Spine2", "Neck", "Spine1", &"upper_torso", 0.132, 0.17, 12.0, -10.0, 14.0, -10.0, 10.0, -10.0, 10.0],
	["Head", "HeadTop_End", "Spine2", &"head", 0.098, 0.21, 5.0, -34.0, 38.0, -42.0, 42.0, -26.0, 26.0],
	["LeftArm", "LeftForeArm", "Spine2", &"left_upper_arm", 0.058, 0.24, 3.4, -62.0, 72.0, -35.0, 40.0, -50.0, 72.0],
	["LeftForeArm", "LeftHand", "LeftArm", &"left_forearm", 0.046, 0.26, 2.3, -5.0, 5.0, -18.0, 18.0, -4.0, 118.0],
	["RightArm", "RightForeArm", "Spine2", &"right_upper_arm", 0.058, 0.24, 3.4, -62.0, 72.0, -40.0, 35.0, -72.0, 50.0],
	["RightForeArm", "RightHand", "RightArm", &"right_forearm", 0.046, 0.26, 2.3, -5.0, 5.0, -18.0, 18.0, -4.0, 118.0],
	["LeftUpLeg", "LeftLeg", "Hips", &"left_thigh", 0.080, 0.44, 7.8, -22.0, 82.0, -20.0, 20.0, -16.0, 36.0],
	["LeftLeg", "LeftFoot", "LeftUpLeg", &"left_shin", 0.058, 0.43, 5.0, -118.0, 4.0, -6.0, 6.0, -4.0, 4.0],
	["RightUpLeg", "RightLeg", "Hips", &"right_thigh", 0.080, 0.44, 7.8, -22.0, 82.0, -20.0, 20.0, -36.0, 16.0],
	["RightLeg", "RightFoot", "RightUpLeg", &"right_shin", 0.058, 0.43, 5.0, -118.0, 4.0, -6.0, 6.0, -4.0, 4.0],
]

## Hit volumes only (no ragdoll body): neck, shoulders, hands, feet. Without
## these a round aimed at those parts never opens a hole.
const EXTRA_HITBOXES := [
	["Neck", "Head", &"head", 0.060, 0.09],
	["LeftShoulder", "LeftArm", &"left_upper_arm", 0.068, 0.11],
	["RightShoulder", "RightArm", &"right_upper_arm", 0.068, 0.11],
	["LeftHand", "LeftHandMiddle1", &"left_forearm", 0.036, 0.10],
	["RightHand", "RightHandMiddle1", &"right_forearm", 0.036, 0.10],
	["LeftFoot", "LeftToeBase", &"left_shin", 0.046, 0.13],
	["RightFoot", "RightToeBase", &"right_shin", 0.046, 0.13],
]

var _owner_char: Node3D
var _skeleton: Skeleton3D
var _anim_player: AnimationPlayer
var _active: bool = false
var _bisected: bool = false
var _pending_disable_hitboxes: bool = false
var _rng := RandomNumberGenerator.new()

## Metadata per anatomical bone short name.
var _specs: Dictionary = {}
## Standing hitbox StaticBody3D per bone short name.
var _hitboxes: Dictionary = {}
## Extra hitboxes that stay live on a ragdoll (hands, feet, neck, shoulders).
var _persist_hitboxes: Dictionary = {}
## Active ragdoll RigidBody3D per bone short name (top_level = true).
var _bodies: Dictionary = {}
## Active Generic6DOFJoint3D keyed by child bone short name (top_level = true).
var _joints: Dictionary = {}
## Disabled/severed zone set.
var _removed_zones: Dictionary = {}
## Rest-pose parent-local transforms & topology for rigid bone reconstruction.
var _rest_local: Array[Transform3D] = []
var _bone_parent: PackedInt32Array = PackedInt32Array()
var _ragdoll_bone_by_idx: Dictionary = {}
## Bridge bones (Neck, LeftShoulder, RightShoulder) -> child physics bone short name.
var _bridge_bones: Dictionary = {}


func setup(owner_char: Node3D, skeleton: Skeleton3D, anim_player: AnimationPlayer = null) -> void:
	clear()
	_rng.randomize()
	_owner_char = owner_char
	_skeleton = skeleton
	_anim_player = anim_player
	if _skeleton == null:
		return
	var bc := _skeleton.get_bone_count()
	_rest_local.resize(bc)
	_bone_parent.resize(bc)
	for i in bc:
		var p := _skeleton.get_bone_parent(i)
		_bone_parent[i] = p
		if p >= 0:
			_rest_local[i] = _skeleton.get_bone_global_rest(p).affine_inverse() * _skeleton.get_bone_global_rest(i)
		else:
			_rest_local[i] = _skeleton.get_bone_global_rest(i)

	_specs.clear()
	_ragdoll_bone_by_idx.clear()
	_bridge_bones.clear()
	for pair in [["Neck", "Head"], ["LeftShoulder", "LeftArm"], ["RightShoulder", "RightArm"]]:
		var idx := VisceralMeshPartitioner.find_bone_clean(_skeleton, pair[0])
		if idx >= 0:
			_bridge_bones[idx] = pair[1]

	for sp in BONE_SPECS:
		var b_name: String = sp[0]
		var c_name: String = sp[1]
		var p_name: String = sp[2]
		var b_idx := VisceralMeshPartitioner.find_bone_clean(_skeleton, b_name)
		if b_idx < 0:
			continue
		var c_idx := VisceralMeshPartitioner.find_bone_clean(_skeleton, c_name)
		var b_rest := _skeleton.get_bone_global_rest(b_idx)
		var axis_vec := Vector3.UP * float(sp[5])
		if c_idx >= 0:
			var c_rest := _skeleton.get_bone_global_rest(c_idx)
			var delta := c_rest.origin - b_rest.origin
			if delta.length() > 0.03:
				axis_vec = delta
		var seg_len := clampf(axis_vec.length(), 0.10, 0.50)
		var axis_dir := axis_vec.normalized()
		var local_dir := (b_rest.basis.inverse() * axis_dir).normalized()
		var local_rot := Basis(Quaternion(Vector3.UP, local_dir))
		var local_center := local_dir * (seg_len * 0.5)
		var bone_to_body := Transform3D(local_rot, local_center)
		_specs[b_name] = {
			"name": b_name,
			"bone_idx": b_idx,
			"parent_name": p_name,
			"zone": sp[3] as StringName,
			"radius": float(sp[4]),
			"length": seg_len,
			"mass": float(sp[6]),
			"x_min": deg_to_rad(float(sp[7])),
			"x_max": deg_to_rad(float(sp[8])),
			"y_min": deg_to_rad(float(sp[9])),
			"y_max": deg_to_rad(float(sp[10])),
			"z_min": deg_to_rad(float(sp[11])),
			"z_max": deg_to_rad(float(sp[12])),
			"bone_to_body": bone_to_body,
			"body_to_bone": bone_to_body.affine_inverse(),
		}
		_ragdoll_bone_by_idx[b_idx] = b_name

	_build_standing_hitboxes()
	_build_extra_hitboxes()
	sync_standing_hitboxes()


func _physics_process(_delta: float) -> void:
	if _pending_disable_hitboxes:
		_pending_disable_hitboxes = false
		for k in _hitboxes:
			if _persist_hitboxes.has(k):
				continue
			var hb: StaticBody3D = _hitboxes[k]
			if is_instance_valid(hb):
				hb.collision_layer = 0
				hb.collision_mask = 0


func clear() -> void:
	_active = false
	_bisected = false
	_pending_disable_hitboxes = false
	_removed_zones.clear()
	for k in _joints:
		var j: Node = _joints[k]
		if is_instance_valid(j):
			j.queue_free()
	_joints.clear()
	for k in _bodies:
		var b: Node = _bodies[k]
		if is_instance_valid(b):
			b.queue_free()
	_bodies.clear()
	for k in _hitboxes:
		var h: Node = _hitboxes[k]
		if is_instance_valid(h):
			h.queue_free()
	_hitboxes.clear()
	_persist_hitboxes.clear()


func is_active() -> bool:
	return _active


func is_bisected() -> bool:
	return _bisected


func get_bone_body(bone_short: String) -> PhysicsBody3D:
	if _active and _bodies.has(bone_short):
		var rb: RigidBody3D = _bodies[bone_short]
		if is_instance_valid(rb):
			return rb
	if _hitboxes.has(bone_short):
		var sb: StaticBody3D = _hitboxes[bone_short]
		if is_instance_valid(sb):
			return sb
	return null


func bone_world_position(bone_short: String) -> Vector3:
	if _active and _bodies.has(bone_short):
		var rb: RigidBody3D = _bodies[bone_short]
		if is_instance_valid(rb):
			return rb.get_global_transform_interpolated().origin
	if _specs.has(bone_short) and _skeleton != null:
		var sp: Dictionary = _specs[bone_short]
		var pose := _skeleton.get_bone_global_pose(int(sp["bone_idx"]))
		return _skeleton.global_transform * (pose * (sp["bone_to_body"] as Transform3D)).origin
	return _owner_char.global_position if _owner_char != null else Vector3.ZERO


func sync_standing_hitboxes() -> void:
	if _skeleton == null:
		return
	var skel_xform := _skeleton.global_transform
	for b_name in _hitboxes:
		if _active and not _persist_hitboxes.has(b_name):
			continue
		var hb: StaticBody3D = _hitboxes[b_name]
		if not is_instance_valid(hb):
			continue
		var sp: Dictionary = _specs[b_name]
		if _removed_zones.has(sp["zone"]):
			hb.collision_layer = 0
			continue
		var pose := _skeleton.get_bone_global_pose(int(sp["bone_idx"]))
		hb.global_transform = skel_xform * pose * (sp["bone_to_body"] as Transform3D)


func activate(hit_bone_short: String = "", impulse_vec: Vector3 = Vector3.ZERO, hit_pos: Vector3 = Vector3.ZERO) -> void:
	if _active or _skeleton == null:
		if _active and impulse_vec.length_squared() > 0.0001:
			apply_bone_impulse(hit_bone_short, impulse_vec, hit_pos)
		return
	_active = true
	if _anim_player != null and is_instance_valid(_anim_player):
		_anim_player.stop()
	# Defer disabling standing hitboxes by 1 physics step so multi-pellet shotgun
	# blasts firing on the exact kill frame never slip through broadphase handoff.
	_pending_disable_hitboxes = true

	var skel_xform := _skeleton.global_transform
	var pm := PhysicsMaterial.new()
	pm.friction = 0.88
	pm.bounce = 0.05

	# Spawn RigidBody3D capsules strictly for surviving zones!
	for sp_raw in BONE_SPECS:
		var b_name: String = sp_raw[0]
		if not _specs.has(b_name):
			continue
		var sp: Dictionary = _specs[b_name]
		if _removed_zones.has(sp["zone"]):
			continue
		var pose := _skeleton.get_bone_global_pose(int(sp["bone_idx"]))
		var body_xform := skel_xform * pose * (sp["bone_to_body"] as Transform3D)

		var rb := _VisceralRagdollPart.new()
		rb.name = "RagBone_" + b_name
		rb.owner_char = _owner_char
		rb.zone = sp["zone"]
		rb.bone_short = b_name
		rb.top_level = true
		rb.mass = float(sp["mass"])
		rb.collision_layer = RAGDOLL_LAYER
		# Self-collision is on so arms can't sink through the torso and legs can't
		# pass through each other; jointed neighbours and pieces that already
		# overlap at activation are excluded in `_add_self_collision_exceptions()`.
		rb.collision_mask = WORLD_LAYER | RAGDOLL_LAYER
		rb.linear_damp = 0.42
		rb.angular_damp = 2.4
		rb.can_sleep = true
		rb.physics_material_override = pm

		var col := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		# Slightly slimmer than the hitboxes so neighbouring limbs (e.g. both thighs)
		# start clear of each other and keep self-collision.
		cap.radius = float(sp["radius"]) * 0.88
		cap.height = maxf(float(sp["length"]), cap.radius * 2.15)
		col.shape = cap
		rb.add_child(col)

		add_child(rb)
		rb.global_transform = body_xform
		rb.reset_physics_interpolation()
		_bodies[b_name] = rb

	_add_self_collision_exceptions()

	# Wire Generic6DOFJoint3D joints with true rest-relative anatomical bone limits!
	for sp_raw in BONE_SPECS:
		var b_name: String = sp_raw[0]
		if not _bodies.has(b_name):
			continue
		var sp: Dictionary = _specs[b_name]
		var p_name: String = sp["parent_name"]
		if p_name == "" or not _bodies.has(p_name):
			continue
		if _bisected and b_name == "Spine1":
			continue
		var p_sp: Dictionary = _specs[p_name]
		var parent_rb: RigidBody3D = _bodies[p_name]
		var child_rb: RigidBody3D = _bodies[b_name]
		var b_idx := int(sp["bone_idx"])
		var p_idx := int(p_sp["bone_idx"])
		var c_pose := _skeleton.get_bone_global_pose(b_idx)
		var p_pose := _skeleton.get_bone_global_pose(p_idx)
		var c_rest := _skeleton.get_bone_global_rest(b_idx)
		var p_rest := _skeleton.get_bone_global_rest(p_idx)

		var joint_world := skel_xform * c_pose
		var joint_pos := joint_world.origin

		# Measure how far the current animated pose is already rotated from T-pose rest
		# in XYZ order (matching Jolt Generic6DOFJoint3D angular decomposition!)
		var rest_rel := p_rest.basis.inverse() * c_rest.basis
		var curr_rel := p_pose.basis.inverse() * c_pose.basis
		var cur_eul := (rest_rel.inverse() * curr_rel).get_euler(EULER_ORDER_XYZ)

		var lx_lo := minf(float(sp["x_min"]) - cur_eul.x, -0.02)
		var lx_hi := maxf(float(sp["x_max"]) - cur_eul.x, 0.02)
		var ly_lo := minf(float(sp["y_min"]) - cur_eul.y, -0.02)
		var ly_hi := maxf(float(sp["y_max"]) - cur_eul.y, 0.02)
		var lz_lo := minf(float(sp["z_min"]) - cur_eul.z, -0.02)
		var lz_hi := maxf(float(sp["z_max"]) - cur_eul.z, 0.02)

		var joint := Generic6DOFJoint3D.new()
		joint.name = "RagJoint_" + b_name
		joint.top_level = true
		add_child(joint)
		joint.global_transform = Transform3D(joint_world.basis.orthonormalized(), joint_pos)
		joint.node_a = parent_rb.get_path()
		joint.node_b = child_rb.get_path()
		# Hard-lock linear translation so joints NEVER stretch apart.
		joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
		joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
		joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
		joint.set_param_x(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, 0.0)
		joint.set_param_x(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, 0.0)
		joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, 0.0)
		joint.set_param_y(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, 0.0)
		joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, 0.0)
		joint.set_param_z(Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, 0.0)
		# Crisp anatomical angular limits.
		joint.set_flag_x(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
		joint.set_flag_y(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
		joint.set_flag_z(Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
		joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, lx_lo)
		joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, lx_hi)
		joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, ly_lo)
		joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, ly_hi)
		joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, lz_lo)
		joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, lz_hi)
		joint.exclude_nodes_from_collision = true
		_joints[b_name] = joint

	if impulse_vec.length_squared() > 0.0001:
		apply_bone_impulse(hit_bone_short, impulse_vec, hit_pos)
	_randomize_collapse()


## Every fall gets its own character: a random sideways drift, a torso twist,
## a little tumble on each body, and often buckling knees.
func _randomize_collapse() -> void:
	if _owner_char == null:
		return
	var basis := _owner_char.global_transform.basis
	var fwd := basis.z.normalized()
	var right := basis.x.normalized()
	var twist := _rng.randf_range(-2.4, 2.4)
	for b_name in _bodies:
		var rb: RigidBody3D = _bodies[b_name]
		if not is_instance_valid(rb):
			continue
		rb.angular_velocity += Vector3(_rng.randfn(0.0, 0.8), _rng.randfn(0.0, 0.8), _rng.randfn(0.0, 0.8))
		var z: StringName = _specs[b_name]["zone"]
		if z == &"upper_torso" or z == &"head":
			rb.angular_velocity += Vector3.UP * twist
	var hips: RigidBody3D = _bodies.get("Hips")
	if hips != null and is_instance_valid(hips):
		var lateral := right * _rng.randf_range(-1.0, 1.0) + fwd * _rng.randf_range(-0.6, 0.6)
		hips.apply_central_impulse(lateral * hips.mass * _rng.randf_range(0.3, 1.0))
		if _rng.randf() < 0.6:
			_buckle_knees(fwd, _rng.randf_range(0.6, 1.4))


func _buckle_knees(fwd: Vector3, strength: float) -> void:
	for shin in ["LeftLeg", "RightLeg"]:
		var rb: RigidBody3D = _bodies.get(shin)
		if rb != null and is_instance_valid(rb):
			rb.apply_central_impulse(-fwd * rb.mass * strength)
	var hips: RigidBody3D = _bodies.get("Hips")
	if hips != null and is_instance_valid(hips):
		hips.apply_central_impulse((Vector3.DOWN * 0.8 + fwd * 0.4) * hips.mass * strength)


## Extra, cause-specific motion on top of the random collapse.
##   &"leg"   : topple toward the missing/shattered leg (side +1 = left, -1 = right)
##   &"head"  : lights-out drop, head snapping with the round
##   &"torso" : spin away from an off-centre hit
func add_collapse_variety(style: StringName, side: float, dir: Vector3) -> void:
	if not _active or _owner_char == null:
		return
	var basis := _owner_char.global_transform.basis
	var fwd := basis.z.normalized()
	var toward_side := basis.x.normalized() * side
	match style:
		&"leg":
			for b_name in ["Spine1", "Spine2"]:
				var rb: RigidBody3D = _bodies.get(b_name)
				if rb != null and is_instance_valid(rb):
					rb.apply_central_impulse((toward_side * 1.3 + Vector3.DOWN * 0.4 + dir * 0.3) * rb.mass * _rng.randf_range(0.5, 0.9))
			var hips: RigidBody3D = _bodies.get("Hips")
			if hips != null and is_instance_valid(hips):
				hips.angular_velocity += fwd * side * _rng.randf_range(2.0, 4.0)
		&"head":
			var head: RigidBody3D = _bodies.get("Head")
			if head != null and is_instance_valid(head):
				head.angular_velocity += dir.cross(Vector3.UP).normalized() * _rng.randf_range(4.0, 8.0)
			if _rng.randf() < 0.5:
				_buckle_knees(fwd, _rng.randf_range(1.0, 1.6))
		&"torso":
			var spin := _rng.randf_range(2.0, 4.0) * (1.0 if _rng.randf() < 0.5 else -1.0)
			for b_name in ["Spine", "Spine1", "Spine2"]:
				var rb: RigidBody3D = _bodies.get(b_name)
				if rb != null and is_instance_valid(rb):
					rb.angular_velocity += Vector3.UP * spin


func _add_self_collision_exceptions() -> void:
	var names: Array = _bodies.keys()
	for i in names.size():
		for j in range(i + 1, names.size()):
			var na: String = names[i]
			var nb: String = names[j]
			var a: RigidBody3D = _bodies[na]
			var b: RigidBody3D = _bodies[nb]
			var jointed := String(_specs[na]["parent_name"]) == nb or String(_specs[nb]["parent_name"]) == na
			if jointed or _capsules_overlap(a, b, 0.012):
				a.add_collision_exception_with(b)


func _capsule_segment(rb: RigidBody3D) -> Array:
	var cap := (rb.get_child(0) as CollisionShape3D).shape as CapsuleShape3D
	var half := maxf(cap.height * 0.5 - cap.radius, 0.0)
	var axis := rb.global_transform.basis.y.normalized()
	var c := rb.global_position
	return [c - axis * half, c + axis * half, cap.radius]


func _capsules_overlap(a: RigidBody3D, b: RigidBody3D, margin: float) -> bool:
	var sa := _capsule_segment(a)
	var sb := _capsule_segment(b)
	var d := _segment_distance(sa[0], sa[1], sb[0], sb[1])
	return d < float(sa[2]) + float(sb[2]) + margin


## Closest distance between segments p1-q1 and p2-q2.
static func _segment_distance(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 1e-8 and e <= 1e-8:
		return r.length()
	if a <= 1e-8:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 1e-8:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			s = clampf((b * f - c * e) / denom, 0.0, 1.0) if denom > 1e-8 else 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return ((p1 + d1 * s) - (p2 + d2 * t)).length()


func apply_bone_impulse(bone_short: String, impulse_vec: Vector3, hit_pos: Vector3) -> void:
	if not _active:
		return
	var target: RigidBody3D = _bodies.get(bone_short)
	if target == null or not is_instance_valid(target):
		target = _bodies.get("Spine2", _bodies.get("Hips"))
	if target == null or not is_instance_valid(target):
		return
	target.sleeping = false
	var clamped := impulse_vec.limit_length(18.0)
	if hit_pos != Vector3.ZERO:
		target.apply_impulse(clamped, (hit_pos - target.global_position).limit_length(0.25))
	else:
		target.apply_central_impulse(clamped)
	for k in _bodies:
		var rb: RigidBody3D = _bodies[k]
		if rb == target or not is_instance_valid(rb):
			continue
		rb.sleeping = false
		var dist := rb.global_position.distance_to(target.global_position)
		if dist < 0.78:
			rb.apply_central_impulse(clamped * (0.30 * (1.0 - dist / 0.78)))


## Removes a severed zone from BOTH standing hitboxes AND active ragdoll,
## returning its linear & angular velocity for seamless gib momentum handoff!
func remove_zone(zone: StringName) -> Dictionary:
	_removed_zones[zone] = true
	var lin_vel := Vector3.ZERO
	var ang_vel := Vector3.ZERO
	for b_name in _specs:
		var sp: Dictionary = _specs[b_name]
		if sp["zone"] != zone:
			continue
		if _hitboxes.has(b_name):
			var hb: StaticBody3D = _hitboxes[b_name]
			if is_instance_valid(hb):
				hb.collision_layer = 0
				hb.collision_mask = 0
		if _joints.has(b_name):
			var j: Node = _joints[b_name]
			if is_instance_valid(j):
				j.queue_free()
			_joints.erase(b_name)
		for ck in _joints.keys():
			if _specs.has(ck) and String(_specs[ck]["parent_name"]) == b_name:
				var cj: Node = _joints[ck]
				if is_instance_valid(cj):
					cj.queue_free()
				_joints.erase(ck)
		if _bodies.has(b_name):
			var rb: RigidBody3D = _bodies[b_name]
			if is_instance_valid(rb):
				lin_vel = rb.linear_velocity
				ang_vel = rb.angular_velocity
				rb.queue_free()
			_bodies.erase(b_name)
	return {"linear_velocity": lin_vel, "angular_velocity": ang_vel}


## Splits the ragdoll cleanly at the waist (`Spine1 <-> Spine`) into TWO
## completely independent articulated ragdolls!
func bisect_waist(push_dir: Vector3 = Vector3.FORWARD) -> void:
	if _bisected:
		return
	_bisected = true
	if not _active:
		activate()
	if _joints.has("Spine1"):
		var j: Node = _joints["Spine1"]
		if is_instance_valid(j):
			j.queue_free()
		_joints.erase("Spine1")
	var dir := push_dir.normalized() if push_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var upper_push := (dir * 1.15 + Vector3(0.18, 0.85, 0.0))
	var lower_push := (-dir * 0.45 + Vector3(-0.12, -0.25, 0.0))
	for b_name in _bodies:
		var rb: RigidBody3D = _bodies[b_name]
		if not is_instance_valid(rb):
			continue
		rb.sleeping = false
		var z: StringName = _specs[b_name]["zone"]
		if z == &"upper_torso" or z == &"head" or z == &"left_upper_arm" or z == &"left_forearm" or z == &"right_upper_arm" or z == &"right_forearm":
			rb.apply_central_impulse(upper_push * rb.mass * 0.24)
		else:
			rb.apply_central_impulse(lower_push * rb.mass * 0.18)


## Drives the visual `Skeleton3D` with RIGID BONE-LENGTH RECONSTRUCTION and
## silky physics-interpolated transforms!
##   - Root physics bodies (`Hips`, plus `Spine1` if bisected, or any detached
##     subtree root) drive BOTH position and rotation.
##   - Every connected child bone preserves its exact anatomical parent-to-child
##     bone length (`computed[parent] * _rest_local[i].origin`) while taking its
##     interpolated physics rotation — ZERO rubber stretching, ZERO boneless fold!
##   - Bridge bones (`Neck`, `LeftShoulder`, `RightShoulder`) smoothly blend
##     45% toward their child limb orientation so shoulders & neck never pinch.
func sync_to_skeleton() -> void:
	if not _active or _skeleton == null:
		return
	var inv_skel := _skeleton.global_transform.affine_inverse()
	var bc := _skeleton.get_bone_count()
	var computed: Array[Transform3D] = []
	computed.resize(bc)
	var has_pose: Array[bool] = []
	has_pose.resize(bc)
	has_pose.fill(false)

	# Pre-fetch interpolated bone transforms in skeleton-local space for active physics bodies.
	var phys_poses: Dictionary = {} # bone_name -> Transform3D (skeleton-local)
	for b_name in _bodies:
		var rb: RigidBody3D = _bodies[b_name]
		if is_instance_valid(rb):
			var sp: Dictionary = _specs[b_name]
			var interp_world := rb.get_global_transform_interpolated() * (sp["body_to_bone"] as Transform3D)
			phys_poses[b_name] = inv_skel * interp_world

	for i in bc:
		var p := _bone_parent[i]
		var parent_ok := p >= 0 and p < i and has_pose[p]

		if _ragdoll_bone_by_idx.has(i):
			var b_name: String = _ragdoll_bone_by_idx[i]
			if phys_poses.has(b_name):
				var phys_t: Transform3D = phys_poses[b_name]
				var is_free_root := (b_name == "Hips") or (_bisected and b_name == "Spine1") or not parent_ok
				if is_free_root:
					computed[i] = Transform3D(phys_t.basis.orthonormalized(), phys_t.origin)
				else:
					# LOCK exact bone length to parent joint origin; take ONLY physics rotation!
					var locked_origin := computed[p] * _rest_local[i].origin
					computed[i] = Transform3D(phys_t.basis.orthonormalized(), locked_origin)
				has_pose[i] = true
				_skeleton.set_bone_global_pose(i, computed[i])
				continue

		if parent_ok:
			var rigid_t := computed[p] * _rest_local[i]
			# Smooth bridge slerp for Neck & Shoulders toward their child physics limb!
			if _bridge_bones.has(i):
				var child_name: String = _bridge_bones[i]
				if phys_poses.has(child_name):
					var c_idx := int(_specs[child_name]["bone_idx"])
					var child_rest_local_inv := _rest_local[c_idx].basis.inverse()
					var target_b := ((phys_poses[child_name] as Transform3D).basis * child_rest_local_inv).orthonormalized()
					var q_from := Quaternion(rigid_t.basis.orthonormalized())
					var q_to := Quaternion(target_b)
					var blended := Basis(q_from.slerp(q_to, 0.42)).orthonormalized()
					rigid_t = Transform3D(blended, rigid_t.origin)
			computed[i] = rigid_t
			has_pose[i] = true
			_skeleton.set_bone_global_pose(i, rigid_t)
		else:
			computed[i] = _skeleton.get_bone_global_pose(i)
			has_pose[i] = true


func _build_standing_hitboxes() -> void:
	for sp_raw in BONE_SPECS:
		var b_name: String = sp_raw[0]
		if not _specs.has(b_name):
			continue
		var sp: Dictionary = _specs[b_name]
		var sb := _VisceralHitboxPart.new()
		sb.name = "Hitbox_" + b_name
		sb.owner_char = _owner_char
		sb.zone = sp["zone"]
		sb.bone_short = b_name
		sb.top_level = true
		sb.collision_layer = HITBOX_LAYER
		sb.collision_mask = 0

		var col := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = float(sp["radius"]) * 1.08
		cap.height = maxf(float(sp["length"]), float(sp["radius"]) * 2.2)
		col.shape = cap
		sb.add_child(col)

		add_child(sb)
		_hitboxes[b_name] = sb


func _build_extra_hitboxes() -> void:
	for sp_raw in EXTRA_HITBOXES:
		var b_name: String = sp_raw[0]
		if _specs.has(b_name):
			continue
		var b_idx := VisceralMeshPartitioner.find_bone_clean(_skeleton, b_name)
		if b_idx < 0:
			continue
		var c_idx := VisceralMeshPartitioner.find_bone_clean(_skeleton, sp_raw[1])
		var b_rest := _skeleton.get_bone_global_rest(b_idx)
		var axis_vec := Vector3.UP * float(sp_raw[4])
		if c_idx >= 0:
			var delta := _skeleton.get_bone_global_rest(c_idx).origin - b_rest.origin
			if delta.length() > 0.02:
				axis_vec = delta
		var seg_len := clampf(axis_vec.length(), 0.06, 0.22)
		var local_dir := (b_rest.basis.inverse() * axis_vec.normalized()).normalized()
		var bone_to_body := Transform3D(Basis(Quaternion(Vector3.UP, local_dir)), local_dir * (seg_len * 0.45))
		_specs[b_name] = {
			"name": b_name,
			"bone_idx": b_idx,
			"parent_name": "",
			"zone": sp_raw[2] as StringName,
			"radius": float(sp_raw[3]),
			"length": seg_len,
			"mass": 1.0,
			"bone_to_body": bone_to_body,
			"body_to_bone": bone_to_body.affine_inverse(),
		}
		var sb := _VisceralHitboxPart.new()
		sb.name = "Hitbox_" + b_name
		sb.owner_char = _owner_char
		sb.zone = sp_raw[2]
		sb.bone_short = b_name
		sb.top_level = true
		sb.collision_layer = HITBOX_LAYER
		sb.collision_mask = 0
		var col := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = float(sp_raw[3])
		cap.height = maxf(seg_len, cap.radius * 2.15)
		col.shape = cap
		sb.add_child(col)
		add_child(sb)
		_hitboxes[b_name] = sb
		_persist_hitboxes[b_name] = true


class _VisceralHitboxPart extends StaticBody3D:
	var owner_char: Node3D
	var zone: StringName
	var bone_short: String

	func receive_visceral_hit(
		hit_pos: Vector3, hit_normal: Vector3, shot_dir: Vector3, damage: float, impulse: float,
		kind: StringName = &"pierce"
	) -> void:
		if owner_char != null and is_instance_valid(owner_char):
			owner_char.call("apply_hit", hit_pos, hit_normal, shot_dir, damage, impulse, zone, bone_short, kind)


class _VisceralRagdollPart extends RigidBody3D:
	var owner_char: Node3D
	var zone: StringName
	var bone_short: String

	func receive_visceral_hit(
		hit_pos: Vector3, hit_normal: Vector3, shot_dir: Vector3, damage: float, impulse: float,
		kind: StringName = &"pierce"
	) -> void:
		if owner_char != null and is_instance_valid(owner_char):
			owner_char.call("apply_hit", hit_pos, hit_normal, shot_dir, damage, impulse, zone, bone_short, kind)

class_name GoreRagdollBuilder
extends RefCounted

## Builds the standing hitbox and the generated ragdoll. This is construction
## only: GoreDummy keeps the simulation, impulses, severing, and visual pose sync
## because those are runtime orchestration.
##
## The ragdoll is a set of plain RigidBody3D bodies in world space, joined with
## ConeTwistJoint3D at the torso/shoulders and a one-sided HingeJoint3D at each
## elbow and knee. PhysicalBone3D is deliberately not used: Godot's physical
## bones mishandle scaled skeletons and this rig's armature is scaled ~22x (see
## GoreBone for the engine issues). Building in world space also means the
## colliders are the sizes the tuning values say they are, and the joint anchors
## sit exactly on the bone pivots.

const WORLD_LAYER := 1
const RAGDOLL_LAYER := 2
## The standing hitbox lives on its own layer, not on RAGDOLL_LAYER. The player's
## capsule has to stop on the body, and the bodies must never be pushed out of
## the capsules they are standing in: one layer shared by both would make the
## first shot start by shoving every limb apart.
const HITBOX_LAYER := 16
## CharacterBody3D of GorePlayer (see gore_player.tscn).
const PLAYER_LAYER := 8
## The standing hit volume stands this far outside the drawn skin, so a player
## pushed against a limb does not get a camera inside it. It is added to the
## hitbox capsules only; the ragdoll bodies keep their measured radii.
const HITBOX_PAD := 0.02
## The burst sweep's only ragdoll pair that penetrated was the shoulder
## capsule against Spine1 (3.1 cm, 3.3 cm mirrored). It is a collider overlap,
## not a skin one: the shoulder body is jointed to the chest through Spine2 and
## shares one continuous skinned surface with it, and the capsule it was built
## with spans the joint interior, which has no flesh - it starts at the shoulder
## pivot, inside the chest. The capsule is inset onto the deltoid below, so the
## collider stops claiming volume inside the torso without adding a contact,
## which is what keeps the settle contract (full self-collision cost 63 frames).
const SHOULDER_CHAIN: Array[StringName] = [&"LeftShoulder", &"RightShoulder"]
## The forearm and hand are the bodies that visibly fold through the chest in a
## limp pile. They join the scoped self-collision family below; the capsule gap
## test still keeps every pair that already touches in the built pose apart.
const FOREARM_CHAIN: Array[StringName] = [
	&"LeftForeArm", &"RightForeArm", &"LeftHand", &"RightHand"
]
## The torso bodies a shoulder may collide with.
const TORSO_CHAIN: Array[StringName] = [
	&"Hips",
	&"Spine",
	&"Spine1",
	&"Spine2",
	&"Neck",
]
## ConeTwistJoint3D spans are in radians, unlike PhysicalBone3D's degree-based
## joint_constraints. Bias and softness are the rigidity knobs.
## A dead body is limp, not a mannequin holding the pose it died in: the bias
## is the speed a joint returns to its built pose. The shipped 0.34 was rigid
## enough to hold an arm out until the settle's quiet timer fired; 0.24 lets the
## body hang from the first solve. The settle ramp still blends this down to
## its measured hold: the current `look settle` mode measures 195 frames to
## first quiet and 20/20 asleep with zero residual motion. The older `look
## ragdoll`'s 119 is a retired harness, not a same-mode A/B.
const JOINT_BIAS := 0.24
const JOINT_SOFTNESS := 0.96
const JOINT_RELAXATION := 1.0
## The hinge stop is the only thing holding a knee or elbow on the anatomical
## side, so it gets a firmer correction than the cone envelope. A 20-degree test
## stop still overshot by 0.72 deg at 0.34; this is the stop that the measured
## 140-degree knee relies on.
const HINGE_LIMIT_BIAS := 0.24
const HINGE_LIMIT_RELAXATION := 1.0
const BODY_LINEAR_DAMP := 0.22
const BODY_ANGULAR_DAMP := 0.55
## The upper arm/thigh is not a distal flail, but it should not swing like the
## pelvis either. This is limb-only: the burst guard severs these bodies before
## the first solve, so the torso chain keeps the shipped 0.55.
const LIMB_PROXIMAL_ANGULAR_DAMP := 0.82
## Bodies whose angular damping is raised: a hand or a foot whipping at the end
## of a chain drags the whole silhouette with it.
const DISTAL_BONES: Array[StringName] = [
	&"LeftShoulder",
	&"RightShoulder",
	&"LeftForeArm",
	&"RightForeArm",
	&"LeftHand",
	&"RightHand",
	&"LeftLeg",
	&"RightLeg",
	&"LeftFoot",
	&"RightFoot",
]
const LIMB_PROXIMAL_BONES: Array[StringName] = [
	&"LeftArm", &"RightArm", &"LeftUpLeg", &"RightUpLeg"
]
## Elbow and knee are the only joints with a one-sided anatomical range in this
## pass. The shoulder/hip stay cone joints and use the per-joint table below.
const HINGE_BONES: Array[StringName] = [
	&"LeftForeArm", &"RightForeArm", &"LeftLeg", &"RightLeg"
]
## Per-joint cone envelopes in degrees (swing, twist), applied by the
## `look ragdoll` settle profile (the gameplay/guard build keeps the shipped
## 48/24 shape envelope). X follows the bone in `_axis_basis`, so twist is the
## joint's axial rotation and swing is its flexion/abduction cone. Every value
## is at or above the measured 48/24 peak and stays inside the regional ranges
## in RESEARCH.md: lumbar 62/48, cervical 60/50, shoulder girdle 58/58,
## glenohumeral 62/48, wrist/forearm 58/58, hip 62/48 and ankle 60/48. These are
## conservative functional limits within the published ranges, not the maximal
## passive ROM. The 48/24 exports remain the fallback for any joint not listed.
## Hips is the root body and has no parent joint, so it is deliberately absent.
const CONE_LIMITS_DEGREES := {
	&"Spine": Vector2(62.0, 48.0),
	&"Spine1": Vector2(62.0, 48.0),
	&"Spine2": Vector2(62.0, 48.0),
	&"Neck": Vector2(60.0, 50.0),
	&"Head": Vector2(60.0, 50.0),
	&"LeftShoulder": Vector2(58.0, 58.0),
	&"RightShoulder": Vector2(58.0, 58.0),
	&"LeftArm": Vector2(62.0, 48.0),
	&"RightArm": Vector2(62.0, 48.0),
	&"LeftHand": Vector2(58.0, 58.0),
	&"RightHand": Vector2(58.0, 58.0),
	&"LeftUpLeg": Vector2(62.0, 48.0),
	&"RightUpLeg": Vector2(62.0, 48.0),
	&"LeftFoot": Vector2(60.0, 48.0),
	&"RightFoot": Vector2(60.0, 48.0),
}


## The full anatomical table made `look settle` 195 -> 256 frames. The shoulders
## and hips are the pair that held the ramp open, so this gameplay subset keeps
## their shipped 48/24 and only gives the spine/neck/head their researched range.
## `look joints` measures the shoulder swing and the head loll around it.
const GAMEPLAY_ANATOMICAL_BONES: Array[StringName] = [&"Neck", &"Head"]

var _dummy: GoreDummy
## The tables above are the shipped Mixamo default. A profile replaces them
## for a rig whose joints are not these names, exactly as it replaces the
## region tables; a model without a profile keeps them.
var _distal_bones: Array = DISTAL_BONES
var _limb_proximal_bones: Array = LIMB_PROXIMAL_BONES
var _hinge_bones: Array = HINGE_BONES
var _shoulder_chain: Array = SHOULDER_CHAIN
var _forearm_chain: Array = FOREARM_CHAIN
var _torso_chain: Array = TORSO_CHAIN
var _cone_limits: Dictionary = CONE_LIMITS_DEGREES
var _gameplay_anatomical: Array = GAMEPLAY_ANATOMICAL_BONES


func _init(dummy: GoreDummy) -> void:
	_dummy = dummy
	_adopt_profile()


func _adopt_profile() -> void:
	var profile: GoreProfile = _dummy.profile
	if profile == null:
		return
	if not profile.distal_bones.is_empty():
		_distal_bones = profile.distal_bones
	if not profile.limb_proximal_bones.is_empty():
		_limb_proximal_bones = profile.limb_proximal_bones
	if not profile.hinge_bones.is_empty():
		_hinge_bones = profile.hinge_bones
	if not profile.shoulder_chain.is_empty():
		_shoulder_chain = profile.shoulder_chain
	if not profile.torso_chain.is_empty():
		_torso_chain = profile.torso_chain
	if not profile.cone_limits_degrees.is_empty():
		_cone_limits = profile.cone_limits_degrees
	if not profile.gameplay_anatomical_bones.is_empty():
		_gameplay_anatomical = profile.gameplay_anatomical_bones


## The cone limits for the current rig: the profile's table when it set one.
func _cone_limit(bone_name: StringName) -> Vector2:
	return _cone_limits.get(bone_name, Vector2(48.0, 24.0))


func build_hitbox() -> GoreHitbox:
	var skeleton := _dummy.skeleton
	var hitbox := GoreHitbox.new()
	hitbox.name = "StandingHitbox"
	hitbox.gore_owner = _dummy
	hitbox.collision_layer = HITBOX_LAYER
	# The two masks name each other (the player scans HITBOX_LAYER), so a player
	# walking into the target stops on it instead of passing through the mesh.
	# Nothing else is on either side: the ragdoll bodies and the gibs stay on
	# layers 2 and 4, so this body can never push the target's own parts apart.
	hitbox.collision_mask = PLAYER_LAYER
	_dummy.add_child(hitbox)
	hitbox.global_transform = _dummy.global_transform

	for bone_name in _dummy.physical_bone_names:
		var bone_idx := skeleton.find_bone(bone_name)
		if bone_idx < 0:
			continue
		var child_idx := _shape_child_bone(bone_idx)
		if child_idx < 0:
			continue
		var a := skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx).origin
		var b := skeleton.global_transform * skeleton.get_bone_global_pose(child_idx).origin
		var local_a := hitbox.to_local(a)
		var local_b := hitbox.to_local(b)
		var segment := local_b - local_a
		var length := segment.length()
		if length < 0.015:
			continue
		var region := _dummy._region_for_bone(bone_name)
		var radius: float = (
			float(_dummy.collider_radius_by_region.get(String(region), 0.07)) + HITBOX_PAD
		)
		var capsule := CapsuleShape3D.new()
		capsule.radius = radius
		capsule.height = maxf(length, radius * 2.05)
		# The shapes are placed by the same rule that keeps them on the
		# animated pose, so a built target and a walking one share it.
		hitbox.add_region_shape(
			capsule, Transform3D.IDENTITY, StringName(region), StringName(bone_name)
		)
	refresh_hitbox(hitbox)
	return hitbox


## Re-places the standing capsules on the animated pose. A target that walks
## no longer stands where the hitbox was built, so a shot would pass through the
## body the player sees and stop on the air where it stood. The shapes are
## mutated in place: their radius stays (it belongs to the region table) and
## their transform and length follow the bones every frame.
func refresh_hitbox(hitbox: GoreHitbox) -> void:
	var skeleton := _dummy.skeleton
	if skeleton == null or hitbox == null or not is_instance_valid(hitbox):
		return
	var shape_index := 0
	for bone_name in _dummy.physical_bone_names:
		var bone_idx := skeleton.find_bone(bone_name)
		if bone_idx < 0:
			continue
		var child_idx := _shape_child_bone(bone_idx)
		if child_idx < 0:
			continue
		var a := skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx).origin
		var b := skeleton.global_transform * skeleton.get_bone_global_pose(child_idx).origin
		var local_a := hitbox.to_local(a)
		var segment := hitbox.to_local(b) - local_a
		var length := segment.length()
		if length < 0.015:
			continue
		if shape_index >= hitbox.get_child_count():
			return
		var shape_node := hitbox.get_child(shape_index) as CollisionShape3D
		shape_index += 1
		if shape_node == null or shape_node.shape == null or shape_node.disabled:
			continue
		var capsule := shape_node.shape as CapsuleShape3D
		if capsule != null:
			capsule.height = maxf(length, capsule.radius * 2.05)
		shape_node.transform = Transform3D(
			Basis(Quaternion(Vector3.UP, segment.normalized())), local_a + segment * 0.5
		)


func build() -> Dictionary:
	var skeleton := _dummy.skeleton
	var root := Node3D.new()
	root.name = "RagdollBodies"
	# Only Model/ under the dummy carries the 0.32 correction, so the dummy's own
	# children are already in world metres and a physics body can live here
	# without inheriting the armature's scale.
	_dummy.add_child(root)
	root.global_transform = _dummy.global_transform

	# One shared material keeps every body's contact response identical.
	var material := PhysicsMaterial.new()
	material.friction = 0.85
	material.bounce = 0.0

	var bodies := {}
	var joints := {}
	for bone_name in _dummy.physical_bone_names:
		var bone_idx := skeleton.find_bone(bone_name)
		if bone_idx < 0:
			continue
		var region := _dummy._region_for_bone(bone_name)
		var radius: float = float(
			_dummy.collider_radius_by_bone.get(
				String(bone_name), _dummy.collider_radius_by_region.get(String(region), 0.07)
			)
		)
		var bone_pose_world: Transform3D = (
			skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx)
		)
		bone_pose_world.basis = bone_pose_world.basis.orthonormalized()

		var body := GoreBone.new()
		body.name = "Bone_" + String(bone_name)
		body.gore_owner = _dummy
		body.bone_name = bone_name
		body.mass = float(
			_dummy.mass_by_bone.get(
				String(bone_name), _dummy.mass_by_region.get(String(region), 2.0)
			)
		)
		body.physics_material_override = material
		body.linear_damp = BODY_LINEAR_DAMP
		# Slightly more angular damping than the old 0.35 keeps a limb from
		# swinging past its envelope and snapping back like rubber.
		var angular_damp := BODY_ANGULAR_DAMP
		if _distal_bones.has(bone_name):
			angular_damp = _dummy.distal_angular_damp
		if _limb_proximal_bones.has(bone_name):
			angular_damp = LIMB_PROXIMAL_ANGULAR_DAMP
		body.angular_damp = angular_damp
		body.gravity_scale = _dummy.ragdoll_gravity_scale
		body.collision_layer = RAGDOLL_LAYER
		# Bodies never collide with each other. A self-colliding ragdoll spends
		# its first frames pushing overlapping capsules apart, and that is where
		# a chain reaction starts. Layer 1 is the room.
		body.collision_mask = WORLD_LAYER
		body.can_sleep = true
		# A bullet push (3-7 m/s) moves a body further in one step than its
		# capsule radius, so a shoulder or foot can reach the floor between two
		# steps and sink into it. Measured without this: a body 2.6 cm under the
		# floor after a burst.
		body.continuous_cd = true
		# Hold the standing pose exactly until the ragdoll is started, so the
		# colliders cannot creep away from the idle mesh before the first shot.
		body.freeze = true

		var body_pose := _body_pose(bone_idx, bone_pose_world)
		root.add_child(body)
		body.global_transform = body_pose
		body.bone_offset = body_pose.affine_inverse() * bone_pose_world
		body.add_child(_make_shape(bone_idx, bone_pose_world, radius))
		bodies[String(bone_name)] = body

	# Joints in a second pass so every parent body exists first.
	for bone_name in _dummy.physical_bone_names:
		var body: GoreBone = bodies.get(String(bone_name))
		if body == null:
			continue
		var parent_name := _nearest_physical_parent(String(bone_name), bodies)
		if parent_name == &"":
			continue
		var joint := _add_joint(
			root, body, bodies[String(parent_name)], skeleton.find_bone(String(bone_name))
		)
		if joint != null:
			joints[String(bone_name)] = joint

	_enable_scoped_self_collision(bodies)

	return {"root": root, "bodies": bodies, "joints": joints}


## The capsule frame for a bone: centred between the bone and its child, with Y
## along that segment. Leaf bones (hands, feet) keep the bone's own frame and get
## a sphere instead.
func _body_pose(bone_idx: int, bone_pose_world: Transform3D) -> Transform3D:
	var skeleton := _dummy.skeleton
	var child_idx := _segment_child_bone(bone_idx)
	if child_idx < 0:
		return bone_pose_world
	var child_world: Vector3 = (
		skeleton.global_transform * skeleton.get_bone_global_pose(child_idx).origin
	)
	var segment := child_world - bone_pose_world.origin
	if segment.length() < 0.01:
		return bone_pose_world
	var rotation := Basis(Quaternion(Vector3.UP, segment.normalized()))
	return Transform3D(rotation, bone_pose_world.origin + segment * 0.5)


func _make_shape(
	bone_idx: int, bone_pose_world: Transform3D, radius: float
) -> CollisionShape3D:
	var skeleton := _dummy.skeleton
	var shape_node := CollisionShape3D.new()
	var child_idx := _segment_child_bone(bone_idx)
	var segment := Vector3.ZERO
	if child_idx >= 0:
		segment = (
			(skeleton.global_transform * skeleton.get_bone_global_pose(child_idx).origin)
			- bone_pose_world.origin
		)
	if child_idx < 0 or segment.length() < 0.01:
		var sphere := SphereShape3D.new()
		sphere.radius = radius
		shape_node.shape = sphere
		return shape_node
	var capsule := CapsuleShape3D.new()
	capsule.radius = radius
	capsule.height = maxf(segment.length(), radius * 2.05)
	shape_node.shape = capsule
	return shape_node


func _add_joint(
	root: Node3D, body: GoreBone, parent_body: GoreBone, bone_idx: int
) -> Joint3D:
	if bone_idx < 0:
		return null
	var skeleton := _dummy.skeleton
	var pivot: Vector3 = (
		skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx).origin
	)
	if _hinge_bones.has(body.bone_name):
		return _add_hinge_joint(root, body, parent_body, bone_idx, pivot)
	var joint := ConeTwistJoint3D.new()
	joint.name = "Joint_" + String(body.bone_name)
	root.add_child(joint)
	joint.global_transform = Transform3D(_axis_basis(_bone_axis_world(bone_idx)), pivot)
	# The anchor is the child bone's pivot, which is also where the parent's
	# capsule ends, so the pair rotates around the real joint instead of a point
	# between two body centres.
	joint.node_a = joint.get_path_to(parent_body)
	joint.node_b = joint.get_path_to(body)
	# The shared envelope is the solver's shape spring. It is the shipped 48/24
	# by default. `anatomical_cone_limits` is an opt-in probe: `look joints`
	# measures the shoulder (29.6 -> 46.4 deg) but the full table cost settle
	# 195 -> 256 frames, so it is not the gameplay default. See RESEARCH.md.
	var limits := Vector2(_dummy.joint_swing_degrees, _dummy.joint_twist_degrees)
	if _dummy.anatomical_cone_limits and _gameplay_anatomical.has(body.bone_name):
		limits = _cone_limit(body.bone_name)
	joint.swing_span = deg_to_rad(limits.x)
	joint.twist_span = deg_to_rad(limits.y)
	var bias := JOINT_BIAS
	var softness := JOINT_SOFTNESS
	joint.bias = bias
	joint.softness = softness
	joint.relaxation = JOINT_RELAXATION
	return joint


## One-sided elbow/knee hinge. The joint's local Z is the flexion axis (Godot's
## HingeJoint3D rotates about local Z), and the rest pose is the hinge's zero.
## Lower 0 stops extension past straight; the upper bound is the published
## flexion range for that joint. AAOS/Physiopedia list 140-150 deg elbow and
## 135 deg knee; 145/140 leaves a small stop margin rather than a hard anatomical
## end stop that reads as a broken rig.
func _add_hinge_joint(
	root: Node3D, body: GoreBone, parent_body: GoreBone, bone_idx: int, pivot: Vector3
) -> HingeJoint3D:
	var axis := _flexion_axis(body.bone_name, bone_idx)
	var joint := HingeJoint3D.new()
	joint.name = "Joint_" + String(body.bone_name)
	root.add_child(joint)
	joint.global_transform = Transform3D(_hinge_basis(axis), pivot)
	joint.node_a = joint.get_path_to(parent_body)
	joint.node_b = joint.get_path_to(body)
	joint.set("angular_limit/enable", true)
	joint.set("angular_limit/lower", 0.0)
	joint.set("angular_limit/upper", deg_to_rad(_flexion_limit_degrees(body.bone_name)))
	var hinge_bias := HINGE_LIMIT_BIAS
	joint.set("angular_limit/bias", hinge_bias)
	joint.set("angular_limit/relaxation", HINGE_LIMIT_RELAXATION)
	joint.set("params/bias", hinge_bias)
	return joint


## The flexion axis from rest geometry: the elbow follows the upper arm and the
## character's forward; the knee follows the thigh and backward. Both are
## perpendicular to the segment the hinge replaces, and both rest poses are
## straight, so the joint's zero is anatomical zero (no hyperextension margin).
func _flexion_axis(bone_name: StringName, bone_idx: int) -> Vector3:
	var skeleton := _dummy.skeleton
	var parent_idx := skeleton.get_bone_parent(bone_idx)
	if parent_idx < 0:
		return _dummy.global_transform.basis.x.normalized()
	var parent_origin: Vector3 = (
		skeleton.global_transform * skeleton.get_bone_global_pose(parent_idx).origin
	)
	var pivot: Vector3 = (
		skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx).origin
	)
	var parent_dir := (pivot - parent_origin).normalized()
	var forward := (-_dummy.global_transform.basis.z).normalized()
	# The leg or arm is read from the region, not from the bone's name: a
	# profile-equipped rig can call its knee something else.
	var axis := parent_dir.cross(forward)
	if String(_dummy._region_for_bone(bone_name)).ends_with("_leg"):
		axis = parent_dir.cross(-forward)
	if axis.length_squared() < 0.000001:
		axis = _dummy.global_transform.basis.x
	return axis.normalized()


func _flexion_limit_degrees(bone_name: StringName) -> float:
	if String(_dummy._region_for_bone(bone_name)).ends_with("_leg"):
		return _dummy.knee_flex_degrees
	return _dummy.elbow_flex_degrees


## HingeJoint3D rotates about local Z; X/Y only need to be perpendicular.
func _hinge_basis(axis: Vector3) -> Basis:
	var z := axis.normalized()
	var up := Vector3.UP
	if absf(z.dot(up)) > 0.95:
		up = Vector3.FORWARD
	var x := (up - z * up.dot(z)).normalized()
	var y := z.cross(x)
	return Basis(x, y, z)


## ConeTwistJoint3D twists around its local X axis, so X follows the limb.
func _axis_basis(axis: Vector3) -> Basis:
	var x := axis.normalized()
	var up := Vector3.UP
	if absf(x.dot(up)) > 0.95:
		up = Vector3.FORWARD
	var y := (up - x * up.dot(x)).normalized()
	var z := x.cross(y)
	return Basis(x, y, z)


func _bone_axis_world(bone_idx: int) -> Vector3:
	var skeleton := _dummy.skeleton
	var origin: Vector3 = (
		skeleton.global_transform * skeleton.get_bone_global_pose(bone_idx).origin
	)
	var child_idx := _segment_child_bone(bone_idx)
	if child_idx >= 0:
		var child_origin: Vector3 = (
			skeleton.global_transform * skeleton.get_bone_global_pose(child_idx).origin
		)
		var along := child_origin - origin
		if along.length() > 0.01:
			return along.normalized()
	var parent_idx := skeleton.get_bone_parent(bone_idx)
	if parent_idx >= 0:
		var parent_origin: Vector3 = (
			skeleton.global_transform * skeleton.get_bone_global_pose(parent_idx).origin
		)
		var back := origin - parent_origin
		if back.length() > 0.01:
			return back.normalized()
	return Vector3.DOWN


## The child that the body's capsule should span: only another ragdoll body, so
## a hand never turns into a 4 cm capsule reaching into a thumb bone. A non-body
## child would leave the hand body with almost no inertia around a joint that is
## not at its centre of mass, which is what let a wrist stretch by 27 cm.
func _segment_child_bone(bone_idx: int) -> int:
	var skeleton := _dummy.skeleton
	for child in skeleton.get_bone_children(bone_idx):
		if _dummy.physical_bone_names.has(skeleton.get_bone_name(child)):
			return child
	return -1


func _shape_child_bone(bone_idx: int) -> int:
	var skeleton := _dummy.skeleton
	var children := skeleton.get_bone_children(bone_idx)
	if children.is_empty():
		return -1
	# Prefer a child that is also a ragdoll body, so the capsule spans a real
	# segment instead of a tiny finger or toe.
	for child in children:
		if _dummy.physical_bone_names.has(skeleton.get_bone_name(child)):
			return child
	return children[0]


func _nearest_physical_parent(bone_name: String, bodies: Dictionary) -> StringName:
	var skeleton := _dummy.skeleton
	var bone_idx := skeleton.find_bone(bone_name)
	if bone_idx < 0:
		return &""
	var parent_idx := skeleton.get_bone_parent(bone_idx)
	while parent_idx >= 0:
		var parent_name := skeleton.get_bone_name(parent_idx)
		if bodies.has(String(parent_name)):
			return parent_name
		parent_idx = skeleton.get_bone_parent(parent_idx)
	return &""


## Turns self-collision on for the arm and torso bodies only and leaves a
## collision exception on every pair that must not collide. A shoulder or a
## forearm against a torso body is the family the burst sweep saw penetrating;
## the masks are a single shared layer, so the exceptions are what keep every
## other pair on the contact-free path that holds the settle contract.
##
## A pair whose capsules already touch in the built pose is excluded too: the
## joint capsules overlap by construction, and the solver would push the body
## apart on the first unfrozen frame.
func _enable_scoped_self_collision(bodies: Dictionary) -> void:
	for bone_name in bodies:
		if (
			not _torso_chain.has(bone_name)
			and not _shoulder_chain.has(bone_name)
			and not _forearm_chain.has(bone_name)
		):
			continue
		var body: GoreBone = bodies[bone_name]
		body.collision_mask = WORLD_LAYER | RAGDOLL_LAYER
	var names: Array = bodies.keys()
	for i in names.size():
		for j in range(i + 1, names.size()):
			var name_a := String(names[i])
			var name_b := String(names[j])
			var a: GoreBone = bodies[names[i]]
			var b: GoreBone = bodies[names[j]]
			if _pair_collides(name_a, name_b, bodies):
				continue
			a.add_collision_exception_with(b)
			b.add_collision_exception_with(a)


## One arm body against one torso body, and not already touching when built.
func _pair_collides(name_a: String, name_b: String, bodies: Dictionary) -> bool:
	var bone_a := StringName(name_a)
	var bone_b := StringName(name_b)
	var arm_a := SHOULDER_CHAIN.has(bone_a) or FOREARM_CHAIN.has(bone_a)
	var arm_b := SHOULDER_CHAIN.has(bone_b) or FOREARM_CHAIN.has(bone_b)
	var mixed := (
		(TORSO_CHAIN.has(bone_a) and arm_b) or (arm_a and TORSO_CHAIN.has(bone_b))
	)
	if not mixed:
		return false
	var body_a: GoreBone = bodies[name_a]
	var body_b: GoreBone = bodies[name_b]
	var shape_a := body_a.get_child(0) as CollisionShape3D
	var shape_b := body_b.get_child(0) as CollisionShape3D
	if shape_a == null or shape_b == null:
		return false
	return _capsule_gap(_capsule_of(shape_a), _capsule_of(shape_b)) > 0.01


## World-space (start, end, radius) of one body's collision shape. A sphere is a
## zero-length segment; a capsule spans its own local Y axis.
func _capsule_of(shape: CollisionShape3D) -> Array:
	var world := shape.global_transform
	if shape.shape is SphereShape3D:
		var center := world.origin
		return [center, center, (shape.shape as SphereShape3D).radius]
	var capsule := shape.shape as CapsuleShape3D
	if capsule == null:
		return [world.origin, world.origin, 0.0]
	var half := maxf(capsule.height * 0.5 - capsule.radius, 0.0)
	return [
		world * Vector3(0.0, half, 0.0),
		world * Vector3(0.0, -half, 0.0),
		capsule.radius,
	]


## Sampled distance between two capsule surfaces; positive means apart.
func _capsule_gap(a: Array, b: Array) -> float:
	var best := INF
	var start_a: Vector3 = a[0]
	var end_a: Vector3 = a[1]
	var start_b: Vector3 = b[0]
	var end_b: Vector3 = b[1]
	for i in 7:
		var point_a := start_a.lerp(end_a, float(i) / 6.0)
		for j in 7:
			var point_b := start_b.lerp(end_b, float(j) / 6.0)
			best = minf(best, point_a.distance_to(point_b))
	return best - float(a[2]) - float(b[2])

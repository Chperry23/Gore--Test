class_name SkeletonGoreBody
extends Node3D

## The skeleton gore model as the inside of a body. Every mesh is its own rigid
## body, jointed to its parent. The security guard mesh is the outer person,
## split onto those same bodies. A hit tears a patch of that shell off so the
## structure shows through. The chest holds a blood pool that spills once he falls.

const MODEL := preload("res://skeleton_gore_model.glb")
const PERSON := preload("res://systems/procedural_gore/assets/character/guard/source/Guard.fbx")
const HOLE_SHADER := preload("res://systems/visceral_gore/shaders/gore_shell_hole.gdshader")
const TARGET_HEIGHT := 1.72
const HITBOX_LAYER := 16
const WORLD_LAYER := 1
const GIB_LAYER := 4
## Whole-body collapse, in accumulated shot damage. One rifle round is about 38.
const COLLAPSE_TRAUMA := 165.0
const TEAR_RADIUS := 0.072

var blood_system: VisceralBloodSystem

var _parts: Array[Part] = []
var _awake: bool = false
var _trauma: float = 0.0
var _fill: float = 0.0
var _pour_cd: float = 0.0
var _pool: MeshInstance3D
var _pool_part: Part
var _person: Node3D
var _shell_skel: Skeleton3D
var _shell_mats: Array[ShaderMaterial] = []
var _holes: Array = []
var _bind_poses: Array[Transform3D] = []
var _cloth_mat: StandardMaterial3D


class Part:
	var part_name: String = ""
	var body: SkeletonGorePart
	var parent: Part
	var joint: Generic6DOFJoint3D
	var rest: Transform3D
	var anchor: Vector3
	var swing: float = 0.4
	var twist: float = 0.25
	var damage: float = 0.0
	var hp: float = 40.0
	var severed: bool = false
	var internal: bool = false
	var inner: MeshInstance3D
	var shell: MeshInstance3D
	var shell_surfaces: Array = []
	var torn: bool = false


func _ready() -> void:
	add_to_group(&"visceral_target")
	_build()


func reset_body() -> void:
	_awake = false
	for part in _parts:
		if part.joint != null and is_instance_valid(part.joint):
			part.joint.queue_free()
		part.joint = null
		part.damage = 0.0
		part.severed = false
		part.torn = false
		if part.inner != null and is_instance_valid(part.inner):
			part.inner.visible = false
		var body := part.body
		if not is_instance_valid(body):
			continue
		body.freeze = true
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.sleeping = true
		body.global_transform = part.rest
		body.reset_physics_interpolation()
		_set_connected_collision(body)
	for part in _parts:
		if part.parent != null:
			part.joint = _make_joint(part)
	_trauma = 0.0
	_fill = 0.0
	for node in get_tree().get_nodes_in_group(&"gore_shell_flap"):
		if node is Node and (node as Node).get_parent() == self:
			(node as Node).queue_free()
	if _pool != null and is_instance_valid(_pool):
		_pool.visible = false
		_pool.scale = Vector3(0.04, 0.02, 0.04)
	_holes.clear()
	_reset_person_pose()
	_upload_holes()


func apply_blast(centre: Vector3, blast_damage: float, blast_radius: float) -> void:
	_wake_all()
	for part in _parts:
		var body := part.body
		if not is_instance_valid(body):
			continue
		var offset := body.global_position - centre
		var dist := offset.length()
		if dist > blast_radius:
			continue
		var falloff := 1.0 - dist / blast_radius
		var dir := offset / maxf(dist, 0.05)
		_hurt(part, blast_damage * falloff, body.global_position, dir, dir * (4.0 + falloff * 6.0))
		if blood_system != null:
			blood_system.spawn_bullet_impact(body.global_position, dir, dir, blast_damage * falloff, 2)


func _build() -> void:
	var model := MODEL.instantiate() as Node3D
	if model == null:
		push_error("SkeletonGoreBody: skeleton_gore_model.glb has no root")
		return
	model.name = "SourceModel"
	add_child(model)
	_fit_model(model)

	var entries: Array[Dictionary] = []
	var by_node: Dictionary = {}
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or mi.get_parent() == null:
			continue
		var owner_node := mi.get_parent()
		var entry := {
			"mesh_node": mi,
			"node": owner_node,
			"name": String(owner_node.name),
		}
		entries.append(entry)
		by_node[owner_node] = entry
	for entry in entries:
		var parent_entry = null
		var cursor: Node = (entry["node"] as Node).get_parent()
		while cursor != null:
			if by_node.has(cursor):
				parent_entry = by_node[cursor]
				break
			cursor = cursor.get_parent()
		entry["parent_entry"] = parent_entry

	var root_entry: Dictionary = {}
	var best_vol := -1.0
	for entry in entries:
		var key := String(entry["name"]).to_lower()
		var mi := entry["mesh_node"] as MeshInstance3D
		var vol := _aabb_volume(mi.global_transform * mi.mesh.get_aabb())
		entry["volume"] = vol
		if key == "torso1up":
			root_entry = entry
		elif root_entry.is_empty() and vol > best_vol:
			best_vol = vol
			root_entry = entry
	for entry in entries:
		if entry["parent_entry"] == null and entry != root_entry:
			entry["parent_entry"] = root_entry

	var part_by_entry: Dictionary = {}
	for entry in entries:
		var mi := entry["mesh_node"] as MeshInstance3D
		var xf := mi.global_transform
		var world_box: AABB = xf * mi.mesh.get_aabb()
		var size := world_box.size.abs()
		var part := Part.new()
		part.part_name = String(entry["name"])
		part.internal = _is_internal(part.part_name)
		var vol: float = maxf(size.x * size.y * size.z, 0.00001)
		var body := SkeletonGorePart.new()
		body.name = "Part_" + part.part_name
		body.owner_body = self
		body.part = part
		body.mass = clampf(vol * 160.0, 0.06, 16.0)
		body.continuous_cd = body.mass < 0.35
		body.linear_damp = 0.18
		body.angular_damp = 0.42
		body.gravity_scale = 1.0
		body.freeze = true
		body.can_sleep = true
		body.collision_layer = HITBOX_LAYER
		body.collision_mask = WORLD_LAYER
		add_child(body)
		body.top_level = true
		body.global_transform = Transform3D(xf.basis.orthonormalized(), world_box.get_center())
		mi.reparent(body)
		mi.global_transform = xf
		part.inner = mi
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if part.part_name.to_lower().contains("eye"):
			mi.sorting_offset = 0.03
		var shape := CollisionShape3D.new()
		shape.name = "Shape"
		_set_shape_from_mesh(shape, mi.mesh, mi.transform)
		body.add_child(shape)
		part.body = body
		part.hp = clampf(body.mass * 16.0, 28.0, 150.0)
		if part.internal:
			part.hp *= 0.65
		part.rest = body.global_transform
		_assign_limits(part, entry["parent_entry"] != null and entry["parent_entry"] != root_entry)
		_parts.append(part)
		part_by_entry[entry] = part
	model.queue_free()

	for entry in entries:
		var part: Part = part_by_entry[entry]
		var parent_entry = entry["parent_entry"]
		if parent_entry == null:
			continue
		part.parent = part_by_entry[parent_entry]
	_relax_stance()
	for part in _parts:
		if part.parent == null:
			continue
		part.anchor = part.parent.body.global_position.lerp(part.body.global_position, 0.5)
		part.joint = _make_joint(part)
	_build_person_shell()
	_build_chest_pool()


func _relax_stance() -> void:
	var waist := _chain_pivot("torso1up", "torso1low", 0.9)
	var slouch := Basis(Vector3.RIGHT, deg_to_rad(-8.0)) * Basis(Vector3.UP, deg_to_rad(5.0))
	_swing_chain(PackedStringArray([
		"torso1up", "brestmuscles", "backmuscles", "neckmuscles",
		"skull", "l_eye", "r_eye", "brain",
		"leftarm", "larmbone", "leftforearm", "lforearmbone", "lefthand",
		"rightarm", "rarmbone", "rightforearm", "rforearmbone", "righthand",
	]), waist, slouch)
	_relax_arm(true)
	_relax_arm(false)
	_relax_leg(true)
	_relax_leg(false)


func _relax_arm(is_left: bool) -> void:
	var upper := "leftarm" if is_left else "rightarm"
	var bone := "larmbone" if is_left else "rarmbone"
	var fore := "leftforearm" if is_left else "rightforearm"
	var fore_bone := "lforearmbone" if is_left else "rforearmbone"
	var hand := "lefthand" if is_left else "righthand"
	var sign := 1.0 if is_left else -1.0
	var shoulder := _chain_pivot(upper, "torso1up", 0.78)
	var carry := Basis(Vector3.FORWARD, deg_to_rad(28.0 * sign)) * Basis(Vector3.RIGHT, deg_to_rad(-16.0))
	_swing_chain(PackedStringArray([upper, bone, fore, fore_bone, hand]), shoulder, carry)
	var elbow := _chain_pivot(fore, upper, 0.62)
	var hinge := Basis(Vector3.RIGHT, deg_to_rad(-32.0))
	_swing_chain(PackedStringArray([fore, fore_bone, hand]), elbow, hinge)


func _relax_leg(is_left: bool) -> void:
	var thigh := "l_leg" if is_left else "rleg"
	var bone := "l_legbone" if is_left else "rlegbone"
	var shin := "l_lowerleg" if is_left else "rlowerleg"
	var shin_bone := "l_leglowerbone" if is_left else "rlowerlegbone"
	var foot := "l_foot" if is_left else "r_foot"
	var sign := 1.0 if is_left else -1.0
	var hip := _chain_pivot(thigh, "buttocks", 0.72)
	_swing_chain(PackedStringArray([thigh, bone, shin, shin_bone, foot]), hip, Basis(Vector3.UP, deg_to_rad(12.0 * sign)))


func _chain_pivot(child_name: String, parent_name: String, toward_parent: float) -> Vector3:
	var child := _part_exact(child_name)
	if child == null or not is_instance_valid(child.body):
		return global_position
	var parent := _part_exact(parent_name)
	if parent == null or not is_instance_valid(parent.body):
		return child.body.global_position
	return child.body.global_position.lerp(parent.body.global_position, toward_parent)


func _swing_chain(names: PackedStringArray, pivot: Vector3, rot: Basis) -> void:
	for entry in names:
		var part := _part_exact(String(entry))
		if part == null or not is_instance_valid(part.body):
			continue
		var body := part.body
		var origin := body.global_position
		body.global_transform = Transform3D(rot * body.global_basis, pivot + rot * (origin - pivot))
		part.rest = body.global_transform


func _slouch_bone(skel: Skeleton3D, bone_name: String, local_rot: Basis) -> void:
	var idx := _bone_index(skel, bone_name)
	if idx < 0:
		return
	var pose := skel.get_bone_pose(idx)
	pose.basis = local_rot * pose.basis
	skel.set_bone_pose(idx, pose)


func _fit_model(model: Node3D) -> void:
	var box := _world_aabb(model)
	var height := box.size.y
	if height < 0.01:
		height = maxf(box.size.x, box.size.z)
	model.scale = Vector3.ONE * (TARGET_HEIGHT / height)
	_face_eyes_forward(model)
	_plant(model)


func _face_eyes_forward(model: Node3D) -> void:
	var eye := Vector3.ZERO
	var eye_count := 0
	var skull := Vector3.ZERO
	var found_skull := false
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.get_parent() == null:
			continue
		var key := String(mi.get_parent().name).to_lower()
		if key.contains("eye"):
			eye += mi.global_position
			eye_count += 1
		elif key == "skull":
			skull = mi.global_position
			found_skull = true
	if eye_count == 0 or not found_skull:
		return
	var fwd := (eye / float(eye_count)) - skull
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		return
	var turn := fwd.normalized().signed_angle_to(Vector3(0.0, 0.0, 1.0), Vector3.UP)
	model.rotate_y(turn)


func _plant(model: Node3D) -> void:
	var box := _world_aabb(model)
	var center := box.get_center()
	model.global_position += Vector3(
		global_position.x - center.x,
		global_position.y - box.position.y + 0.02,
		global_position.z - center.z
	)


func _assign_limits(part: Part, has_limb_parent: bool) -> void:
	var key := part.part_name.to_lower()
	if part.internal:
		part.swing = 0.12
		part.twist = 0.08
	elif not has_limb_parent and (key.contains("torso") or key.contains("buttock") or key.contains("back") or key.contains("brest") or key.contains("neck")):
		part.swing = 0.22
		part.twist = 0.16
	elif key.contains("skull"):
		part.swing = 0.55
		part.twist = 0.4
	else:
		part.swing = 0.7
		part.twist = 0.4


func _make_joint(part: Part) -> Generic6DOFJoint3D:
	var joint := Generic6DOFJoint3D.new()
	joint.name = "Joint_" + part.part_name
	joint.top_level = true
	add_child(joint)
	joint.global_transform = Transform3D(Basis.IDENTITY, part.anchor)
	joint.node_a = part.parent.body.get_path()
	joint.node_b = part.body.get_path()
	for axis in ["x", "y", "z"]:
		joint.call("set_flag_" + axis, Generic6DOFJoint3D.FLAG_ENABLE_LINEAR_LIMIT, true)
		joint.call("set_param_" + axis, Generic6DOFJoint3D.PARAM_LINEAR_LOWER_LIMIT, 0.0)
		joint.call("set_param_" + axis, Generic6DOFJoint3D.PARAM_LINEAR_UPPER_LIMIT, 0.0)
		joint.call("set_flag_" + axis, Generic6DOFJoint3D.FLAG_ENABLE_ANGULAR_LIMIT, true)
	var swing := part.swing
	var twist := part.twist
	joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -swing)
	joint.set_param_x(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, swing)
	joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -twist)
	joint.set_param_y(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, twist)
	joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_LOWER_LIMIT, -swing)
	joint.set_param_z(Generic6DOFJoint3D.PARAM_ANGULAR_UPPER_LIMIT, swing)
	joint.exclude_nodes_from_collision = true
	return joint


func receive_part_hit(
	part: Part,
	hit_pos: Vector3,
	hit_normal: Vector3,
	shot_dir: Vector3,
	damage: float,
	impulse: float
) -> void:
	var dir := shot_dir.normalized() if shot_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var push := dir * clampf(impulse, 1.5, 14.0)
	_hurt(part, damage, hit_pos, hit_normal, push)
	if blood_system != null:
		var stage := 2 if part.torn else 1
		blood_system.spawn_bullet_impact(hit_pos, hit_normal, dir, damage, stage)


func _hurt(part: Part, damage: float, hit_pos: Vector3, hit_normal: Vector3, push: Vector3) -> void:
	var body := part.body
	if not is_instance_valid(body):
		return
	part.damage += damage
	_trauma += damage
	if _awake:
		body.freeze = false
		body.sleeping = false
		body.apply_impulse(push, hit_pos - body.global_position)
	var ripped := _tear_shell(part, hit_pos, hit_normal)
	if ripped and _is_chest(part):
		_add_chest_blood(0.32)
	if part.damage < part.hp or part.severed:
		_maybe_collapse()
		return
	part.severed = true
	if part.parent == null:
		if _awake:
			for other in _parts:
				if other.parent == part:
					_break_off(other, hit_normal)
		_maybe_collapse()
		return
	_break_off(part, hit_normal)
	_maybe_collapse()


func _break_off(part: Part, hit_normal: Vector3) -> void:
	if part.joint != null and is_instance_valid(part.joint):
		part.joint.queue_free()
	part.joint = null
	part.severed = true
	var body := part.body
	if not is_instance_valid(body):
		return
	body.freeze = false
	body.sleeping = false
	body.collision_layer = HITBOX_LAYER | GIB_LAYER
	body.collision_mask = WORLD_LAYER | GIB_LAYER
	var away := hit_normal.normalized() if hit_normal.length_squared() > 0.0001 else Vector3.UP
	body.apply_impulse(away * clampf(body.mass * 3.5, 1.2, 9.0))


func _wake_all() -> void:
	if _awake:
		return
	_awake = true
	for part in _parts:
		var body := part.body
		if is_instance_valid(body) and not part.severed:
			body.freeze = false
			body.sleeping = false


func _set_connected_collision(body: RigidBody3D) -> void:
	body.collision_layer = HITBOX_LAYER
	body.collision_mask = WORLD_LAYER


func _maybe_collapse() -> void:
	if _awake:
		return
	var severed_n := 0
	for part in _parts:
		if part.severed:
			severed_n += 1
	if _trauma < COLLAPSE_TRAUMA and severed_n < 3:
		return
	_wake_all()


func _is_chest(part: Part) -> bool:
	var key := part.part_name.to_lower()
	return key.contains("torso") or key.contains("brest") or key.contains("back") or key.contains("buttock")


func _physics_process(delta: float) -> void:
	if _shell_should_drive():
		_drive_shell()
	_grow_tears(delta)
	_upload_holes()
	if _pool == null or _fill <= 0.02 or not _awake or _pool_part == null:
		return
	var body := _pool_part.body
	if not is_instance_valid(body):
		return
	if body.global_basis.y.dot(Vector3.UP) > 0.72:
		return
	_pour_cd -= delta
	var pour := minf(_fill, delta * 0.55)
	_fill -= pour
	_update_pool()
	if _pour_cd > 0.0 or blood_system == null:
		return
	_pour_cd = 0.12
	var origin := _pool.global_position
	var spill := (Vector3.DOWN + Vector3.DOWN - body.global_basis.y).normalized()
	blood_system.spawn_directional_spray(origin, spill, 36, 1.4, 4.2, 0.35, 1.3)
	blood_system.spawn_bits(origin, spill, 4, 1.2, 2.8)
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var query := PhysicsRayQueryParameters3D.create(origin, origin + Vector3.DOWN * 4.0, WORLD_LAYER)
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		blood_system.spawn_pool(hit["position"], hit["normal"], 0.28 + _fill * 0.55, 3.5)
		blood_system.spawn_streak(hit["position"], hit["normal"], spill, 0.55, 0.16)


func _set_shape_from_mesh(shape: CollisionShape3D, mesh: Mesh, to_body: Transform3D) -> void:
	var convex := mesh.create_convex_shape(true, false) as ConvexPolygonShape3D
	if convex != null and convex.points.size() >= 4:
		var pts := convex.points
		for i in pts.size():
			pts[i] = to_body * pts[i]
		convex.points = pts
		shape.shape = convex
		shape.transform = Transform3D.IDENTITY
		return
	var box := BoxShape3D.new()
	var bounds := mesh.get_aabb()
	box.size = (to_body.basis * bounds.size).abs().max(Vector3(0.02, 0.02, 0.02))
	shape.shape = box
	shape.transform = Transform3D(Basis.IDENTITY, to_body * bounds.get_center())


## The guard's imported vertices are a flat bind-pose blob. Godot's skinning
## is what stands him up, so the shell stays on his skeleton instead of being
## rebuilt from those raw vertices.
func _build_person_shell() -> void:
	var person := PERSON.instantiate() as Node3D
	if person == null:
		_show_all_inners()
		return
	person.name = "Person"
	add_child(person)
	var skel := person.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel == null:
		person.queue_free()
		_show_all_inners()
		return
	var rig_h := _rig_height(skel)
	var body_h := maxf(_world_aabb(self).size.y, 0.3)
	person.scale = Vector3.ONE * (body_h / rig_h)
	_face_person(person)
	_plant_person(person, skel)
	_bind_poses.clear()
	for i in skel.get_bone_count():
		_bind_poses.append(skel.get_bone_pose(i))
	_match_limb_pose(person)
	_shell_skel = skel
	_person = person
	_install_hole_materials(person)
	var host := _part_exact("torso1up")
	if host != null and is_instance_valid(host.body):
		person.reparent(host.body, true)


func _face_person(person: Node3D) -> void:
	var skel := person.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel == null:
		return
	var left: Variant = _bone_world(skel, "LeftArm")
	var right: Variant = _bone_world(skel, "RightArm")
	if left == null or right == null:
		return
	var across: Vector3 = left - right
	across.y = 0.0
	if across.length_squared() < 0.0001:
		return
	var fwd := Vector3.UP.cross(across.normalized())
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		return
	person.rotate_y(fwd.normalized().signed_angle_to(Vector3(0.0, 0.0, 1.0), Vector3.UP))


func _bone_world(skel: Skeleton3D, short_name: String) -> Variant:
	var idx := _bone_index(skel, short_name)
	if idx < 0:
		return null
	return (skel.global_transform * skel.get_bone_global_rest(idx)).origin


func _bone_index(skel: Skeleton3D, short_name: String) -> int:
	for i in skel.get_bone_count():
		if _plain_bone(String(skel.get_bone_name(i))) == short_name:
			return i
	return -1


func _plain_bone(raw: String) -> String:
	var cleaned := raw.replace("mixamorig_", "").replace("mixamorig:", "")
	var split_at := cleaned.rfind("_")
	if split_at > 0 and cleaned.substr(split_at + 1).is_valid_int():
		cleaned = cleaned.substr(0, split_at)
	return cleaned


## Point the guard's limbs at the gore parts, which already sit in the relaxed stance.
func _match_limb_pose(person: Node3D) -> void:
	var skel := person.find_child("Skeleton3D", true, false) as Skeleton3D
	if skel == null:
		return
	_aim_named(skel, "LeftArm", "LeftForeArm", "leftarm", "leftforearm")
	_aim_named(skel, "LeftForeArm", "LeftHand", "leftforearm", "lefthand")
	_aim_named(skel, "RightArm", "RightForeArm", "rightarm", "rightforearm")
	_aim_named(skel, "RightForeArm", "RightHand", "rightforearm", "righthand")
	_aim_named(skel, "Neck", "Head", "neckmuscles", "skull")
	_aim_named(skel, "LeftUpLeg", "LeftLeg", "l_leg", "l_lowerleg")
	_aim_named(skel, "LeftLeg", "LeftFoot", "l_lowerleg", "l_foot")
	_aim_named(skel, "RightUpLeg", "RightLeg", "rleg", "rlowerleg")
	_aim_named(skel, "RightLeg", "RightFoot", "rlowerleg", "r_foot")
	_slouch_bone(skel, "Spine", Basis(Vector3.RIGHT, deg_to_rad(-7.0)))
	_slouch_bone(skel, "Spine1", Basis(Vector3.RIGHT, deg_to_rad(-8.0)))
	_slouch_bone(skel, "Head", Basis(Vector3.RIGHT, deg_to_rad(8.0)))


func _aim_named(skel: Skeleton3D, bone_name: String, child_name: String, from_part: String, to_part: String) -> void:
	var bone_idx := _bone_index(skel, bone_name)
	var child_idx := _bone_index(skel, child_name)
	var from := _part_exact(from_part)
	var to := _part_exact(to_part)
	if bone_idx < 0 or child_idx < 0 or from == null or to == null:
		return
	var desired := to.body.global_position - from.body.global_position
	if desired.length_squared() < 0.0001:
		return
	var g := skel.global_transform
	var pose := skel.get_bone_global_pose(bone_idx)
	var child_pose := skel.get_bone_global_pose(child_idx)
	var origin := (g * pose).origin
	var current := (g * child_pose).origin - origin
	if current.length_squared() < 0.0001:
		return
	var rot := Quaternion(current.normalized(), desired.normalized())
	var new_global := Transform3D(Basis(rot) * g.basis * pose.basis, origin)
	var new_skel: Transform3D = g.affine_inverse() * new_global
	var parent := skel.get_bone_parent(bone_idx)
	var parent_pose := skel.get_bone_global_pose(parent) if parent >= 0 else Transform3D.IDENTITY
	skel.set_bone_pose(bone_idx, parent_pose.affine_inverse() * new_skel)


func _part_exact(part_name: String) -> Part:
	var key := part_name.to_lower()
	for part in _parts:
		if part.part_name.to_lower() == key:
			return part
	return null


func _bake_person_surface(
	mi: MeshInstance3D,
	skel: Skeleton3D,
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	arrays: Array
) -> Array:
	var baked_v := PackedVector3Array()
	var baked_n := PackedVector3Array()
	baked_v.resize(verts.size())
	baked_n.resize(verts.size())
	var skin := mi.skin
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	if arrays[Mesh.ARRAY_BONES] is PackedInt32Array:
		bones = arrays[Mesh.ARRAY_BONES]
	if arrays[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array:
		weights = arrays[Mesh.ARRAY_WEIGHTS]
	var bones_per := 4
	if mi.mesh.surface_get_format(0) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS:
		bones_per = 8
	var can_skin := (
		skel != null
		and skin != null
		and bones.size() >= verts.size() * bones_per
		and weights.size() >= verts.size() * bones_per
	)
	var xf := mi.global_transform
	var n_basis := xf.basis.orthonormalized()
	for i in verts.size():
		var n := norms[i] if i < norms.size() else Vector3.UP
		if can_skin:
			var point := _skin_point(skel, skin, bones, weights, bones_per, i, verts[i])
			baked_v[i] = skel.global_transform * point
			var turned := _skin_normal(skel, skin, bones, weights, bones_per, i, n)
			baked_n[i] = (skel.global_transform.basis * turned).normalized()
		else:
			baked_v[i] = xf * verts[i]
			baked_n[i] = (n_basis * n).normalized()
	return [baked_v, baked_n]


func _skin_point(
	skel: Skeleton3D,
	skin: Skin,
	bones: PackedInt32Array,
	weights: PackedFloat32Array,
	bones_per: int,
	vert_i: int,
	point: Vector3
) -> Vector3:
	var acc := Vector3.ZERO
	var wsum := 0.0
	var base := vert_i * bones_per
	for k in bones_per:
		var weight := weights[base + k]
		if weight <= 0.001:
			continue
		var bind_i := bones[base + k]
		if bind_i < 0 or bind_i >= skin.get_bind_count():
			continue
		var bone_i := skin.get_bind_bone(bind_i)
		if bone_i < 0 or bone_i >= skel.get_bone_count():
			continue
		acc += weight * (skel.get_bone_global_pose(bone_i) * skin.get_bind_pose(bind_i) * point)
		wsum += weight
	if wsum < 0.001:
		return point
	return acc / wsum


func _skin_normal(
	skel: Skeleton3D,
	skin: Skin,
	bones: PackedInt32Array,
	weights: PackedFloat32Array,
	bones_per: int,
	vert_i: int,
	normal: Vector3
) -> Vector3:
	var acc := Vector3.ZERO
	var wsum := 0.0
	var base := vert_i * bones_per
	for k in bones_per:
		var weight := weights[base + k]
		if weight <= 0.001:
			continue
		var bind_i := bones[base + k]
		if bind_i < 0 or bind_i >= skin.get_bind_count():
			continue
		var bone_i := skin.get_bind_bone(bind_i)
		if bone_i < 0 or bone_i >= skel.get_bone_count():
			continue
		var basis := skel.get_bone_global_pose(bone_i).basis * skin.get_bind_pose(bind_i).basis
		acc += weight * (basis * normal)
		wsum += weight
	if wsum < 0.001:
		return normal.normalized()
	return (acc / wsum).normalized()


func _push_shell_tri(
	buckets: Dictionary,
	part: Part,
	mat: Material,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	n0: Vector3,
	n1: Vector3,
	n2: Vector3,
	uv0: Vector2,
	uv1: Vector2,
	uv2: Vector2
) -> void:
	if not buckets.has(part):
		buckets[part] = []
	var surfaces: Array = buckets[part]
	var surf: Dictionary = {}
	var found := false
	for existing in surfaces:
		if (existing as Dictionary)["material"] == mat:
			surf = existing
			found = true
			break
	if not found:
		surf = {"material": mat, "verts": [], "norms": [], "uvs": []}
		surfaces.append(surf)
	var verts: Array = surf["verts"]
	var norms: Array = surf["norms"]
	var uvs: Array = surf["uvs"]
	verts.append(v0)
	verts.append(v1)
	verts.append(v2)
	norms.append(n0)
	norms.append(n1)
	norms.append(n2)
	uvs.append(uv0)
	uvs.append(uv1)
	uvs.append(uv2)


func _commit_shell(part: Part, surfaces: Array) -> void:
	var stored: Array = []
	var mesh := ArrayMesh.new()
	for surf in surfaces:
		var raw_v: Array = surf["verts"]
		if raw_v.size() < 3:
			continue
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		var uvs := PackedVector2Array()
		var indices := PackedInt32Array()
		verts.resize(raw_v.size())
		norms.resize(raw_v.size())
		uvs.resize(raw_v.size())
		indices.resize(raw_v.size())
		var raw_n: Array = surf["norms"]
		var raw_uv: Array = surf["uvs"]
		for i in raw_v.size():
			verts[i] = raw_v[i]
			norms[i] = raw_n[i]
			uvs[i] = raw_uv[i]
			indices[i] = i
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_NORMAL] = norms
		arr[Mesh.ARRAY_TEX_UV] = uvs
		arr[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, surf["material"])
		stored.append({
			"verts": verts,
			"norms": norms,
			"uvs": uvs,
			"indices": indices.duplicate(),
			"original": indices.duplicate(),
			"material": surf["material"],
		})
	if stored.is_empty():
		return
	var shell := MeshInstance3D.new()
	shell.name = "Shell"
	shell.mesh = mesh
	part.body.add_child(shell)
	part.shell = shell
	part.shell_surfaces = stored
	var shape := part.body.get_node_or_null("Shape") as CollisionShape3D
	if shape != null:
		_set_shape_from_mesh(shape, mesh, Transform3D.IDENTITY)


func _restore_shell(part: Part) -> void:
	if part.shell_surfaces.is_empty():
		return
	for surf in part.shell_surfaces:
		surf["indices"] = (surf["original"] as PackedInt32Array).duplicate()
	_rebuild_shell_mesh(part)


func _tear_shell(part: Part, hit_pos: Vector3, hit_normal: Vector3) -> bool:
	if not is_instance_valid(part.body):
		return false
	var away := hit_normal.normalized() if hit_normal.length_squared() > 0.0001 else Vector3.UP
	var local := part.body.global_transform.affine_inverse() * (hit_pos + away * 0.02)
	_open_tear(part, local, 0.012, 0.048 + randf() * 0.012)
	_reveal_part(part)
	part.torn = true
	return true


func _open_tear(part: Part, local: Vector3, radius: float, target: float) -> void:
	if _holes.size() >= 8:
		return
	_holes.append({
		"part": part,
		"local": local,
		"radius": radius,
		"target": target,
		"age": 0.0,
		"seed": randf(),
		"scraps": 0,
		"split": false,
	})


func _grow_tears(delta: float) -> void:
	var born: Array = []
	for hole in _holes:
		var age := float(hole["age"]) + delta
		hole["age"] = age
		var t := clampf(age / 1.6, 0.0, 1.0)
		var opened := t * t * (3.0 - 2.0 * t)
		var target := float(hole["target"])
		hole["radius"] = lerpf(0.004, target, opened)
		var part: Part = hole["part"]
		if part == null or not is_instance_valid(part.body):
			continue
		var due := int(floor(opened * 3.0))
		var at := part.body.global_transform * (hole["local"] as Vector3)
		while int(hole["scraps"]) < due:
			hole["scraps"] = int(hole["scraps"]) + 1
			var peel := at - part.body.global_position
			if peel.length_squared() < 0.0001:
				peel = Vector3.FORWARD
			_spawn_cloth_scrap(at, peel.normalized())
		if not bool(hole["split"]) and age > 0.45 and _holes.size() + born.size() < 8:
			hole["split"] = true
			var down := part.body.global_transform.affine_inverse().basis * Vector3.DOWN
			born.append({
				"part": part,
				"local": (hole["local"] as Vector3) + down * (0.02 + float(hole["radius"])),
				"target": target * 0.62,
			})
	for extra in born:
		_open_tear(extra["part"], extra["local"], 0.004, float(extra["target"]))


func _rebuild_shell_mesh(part: Part) -> void:
	if part.shell == null or not is_instance_valid(part.shell):
		return
	var mesh := ArrayMesh.new()
	for surf in part.shell_surfaces:
		var indices: PackedInt32Array = surf["indices"]
		if indices.size() < 3:
			continue
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = surf["verts"]
		arr[Mesh.ARRAY_NORMAL] = surf["norms"]
		arr[Mesh.ARRAY_TEX_UV] = surf["uvs"]
		arr[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, surf["material"])
	part.shell.mesh = mesh


func _spawn_flap(part: Part, flap_sets: Array, hit_pos: Vector3, hit_normal: Vector3) -> void:
	var mesh := ArrayMesh.new()
	var xf := part.body.global_transform
	for piece in flap_sets:
		var surf: Dictionary = piece["surf"]
		var indices: PackedInt32Array = piece["indices"]
		var verts: PackedVector3Array = surf["verts"]
		var norms: PackedVector3Array = surf["norms"]
		var uvs: PackedVector2Array = surf["uvs"]
		var local_v := PackedVector3Array()
		var local_n := PackedVector3Array()
		var local_uv := PackedVector2Array()
		var local_i := PackedInt32Array()
		local_v.resize(indices.size())
		local_n.resize(indices.size())
		local_uv.resize(indices.size())
		local_i.resize(indices.size())
		for i in indices.size():
			var src := indices[i]
			local_v[i] = xf * verts[src] - hit_pos
			local_n[i] = (xf.basis * norms[src]).normalized()
			local_uv[i] = uvs[src] if src < uvs.size() else Vector2.ZERO
			local_i[i] = i
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = local_v
		arr[Mesh.ARRAY_NORMAL] = local_n
		arr[Mesh.ARRAY_TEX_UV] = local_uv
		arr[Mesh.ARRAY_INDEX] = local_i
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, surf["material"])
	if mesh.get_surface_count() == 0:
		return
	var flap := RigidBody3D.new()
	flap.name = "ShellFlap"
	flap.top_level = true
	flap.mass = 0.12
	flap.continuous_cd = true
	flap.collision_layer = GIB_LAYER
	flap.collision_mask = WORLD_LAYER
	add_child(flap)
	flap.add_to_group(&"gore_shell_flap")
	flap.global_position = hit_pos
	flap.global_basis = Basis.IDENTITY
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	flap.add_child(visual)
	var away := hit_normal.normalized() if hit_normal.length_squared() > 0.0001 else Vector3.UP
	flap.apply_impulse(away * 1.8 + Vector3.UP * 0.35)
	flap.apply_torque_impulse(Vector3(randf_range(-0.5, 0.5), randf_range(-0.5, 0.5), randf_range(-0.5, 0.5)))


func _nearest_outer(point: Vector3) -> Part:
	var best: Part = null
	var best_d := INF
	for part in _parts:
		if part.internal or part.body == null:
			continue
		var dist := part.body.global_position.distance_squared_to(point)
		if dist < best_d:
			best_d = dist
			best = part
	return best


func _show_all_inners() -> void:
	for part in _parts:
		if part.inner != null and is_instance_valid(part.inner):
			part.inner.visible = true
			part.inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _rig_height(skel: Skeleton3D) -> float:
	var top: Variant = _bone_world(skel, "HeadTop_End")
	if top == null:
		top = _bone_world(skel, "Head")
	var low := 1000.0
	for bone_name in ["LeftFoot", "RightFoot", "LeftToeBase", "RightToeBase"]:
		var point: Variant = _bone_world(skel, bone_name)
		if point != null:
			low = minf(low, (point as Vector3).y)
	if top == null or low > 100.0:
		return 1.7
	return maxf((top as Vector3).y - low, 0.3)


func _plant_person(person: Node3D, skel: Skeleton3D) -> void:
	var hips: Variant = _bone_world(skel, "Hips")
	var left: Variant = _bone_world(skel, "LeftFoot")
	var right: Variant = _bone_world(skel, "RightFoot")
	if hips == null or left == null or right == null:
		return
	var low := minf((left as Vector3).y, (right as Vector3).y)
	var hips_v := hips as Vector3
	person.global_position += Vector3(
		global_position.x - hips_v.x,
		global_position.y + 0.09 - low,
		global_position.z - hips_v.z
	)


func _install_hole_materials(person: Node3D) -> void:
	for node in person.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		if String(mi.name).to_lower().contains("shadow"):
			mi.visible = false
			continue
		for s in mi.mesh.get_surface_count():
			var source := mi.mesh.surface_get_material(s)
			if _cloth_mat == null and source is StandardMaterial3D:
				_cloth_mat = (source as StandardMaterial3D).duplicate() as StandardMaterial3D
				_cloth_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			var hole_mat := _make_hole_material(source)
			mi.set_surface_override_material(s, hole_mat)
			_shell_mats.append(hole_mat)


func _make_hole_material(source: Material) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = HOLE_SHADER
	var tint := Color.WHITE
	var rough := 0.55
	var tex: Texture2D = null
	if source is StandardMaterial3D:
		var std := source as StandardMaterial3D
		tint = std.albedo_color
		rough = std.roughness
		tex = std.albedo_texture
	mat.set_shader_parameter("albedo_tint", tint)
	mat.set_shader_parameter("roughness_amt", rough)
	mat.set_shader_parameter("use_albedo_tex", tex != null)
	if tex != null:
		mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("hole_count", 0)
	return mat


## Materials this body first draws only after a hit, for the lab's shader warm-up.
func warmup_materials() -> Array[Material]:
	var out: Array[Material] = []
	if _cloth_mat != null:
		out.append(_cloth_mat)
	return out


func _reveal_part(part: Part) -> void:
	if part.inner != null and is_instance_valid(part.inner):
		part.inner.visible = true
		part.inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for other in _parts:
		if other.parent == part and other.internal:
			_reveal_part(other)


func _shell_should_drive() -> bool:
	if _shell_skel == null:
		return false
	if _awake:
		return true
	for part in _parts:
		if part.severed:
			return true
	return false


func _drive_shell() -> void:
	if _shell_skel == null or _person == null:
		return
	for i in mini(_bind_poses.size(), _shell_skel.get_bone_count()):
		_shell_skel.set_bone_pose(i, _bind_poses[i])
	_match_limb_pose(_person)


func _reset_person_pose() -> void:
	_drive_shell()


func _upload_holes() -> void:
	var pts := PackedVector3Array()
	var radii := PackedFloat32Array()
	var seeds := PackedFloat32Array()
	pts.resize(8)
	radii.resize(8)
	seeds.resize(8)
	var count := mini(_holes.size(), 8)
	for i in count:
		var hole: Dictionary = _holes[i]
		var part: Part = hole["part"]
		radii[i] = float(hole["radius"])
		seeds[i] = float(hole["seed"])
		if part != null and is_instance_valid(part.body):
			pts[i] = part.body.global_transform * (hole["local"] as Vector3)
	for mat in _shell_mats:
		if not is_instance_valid(mat):
			continue
		mat.set_shader_parameter("hole_count", count)
		mat.set_shader_parameter("hole_pos", pts)
		mat.set_shader_parameter("hole_radius", radii)
		mat.set_shader_parameter("hole_seed", seeds)


func _spawn_cloth_scrap(hit_pos: Vector3, away: Vector3) -> void:
	var n := away.normalized() if away.length_squared() > 0.0001 else Vector3.UP
	var t := n.cross(Vector3.UP)
	if t.length_squared() < 0.0001:
		t = n.cross(Vector3.RIGHT)
	t = t.normalized()
	var b := n.cross(t).normalized()
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	verts.append(Vector3.ZERO)
	norms.append(n)
	uvs.append(Vector2(0.5, 0.5))
	for i in 6:
		var ang := TAU * float(i) / 6.0
		var wobble := 0.018 + 0.008 * sin(ang * 3.0)
		verts.append(t * cos(ang) * wobble + b * sin(ang) * wobble + n * 0.004)
		norms.append(n)
		uvs.append(Vector2(0.5 + cos(ang) * 0.5, 0.5 + sin(ang) * 0.5))
		indices.append(0)
		indices.append(1 + i)
		indices.append(1 + ((i + 1) % 6))
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if _cloth_mat != null:
		mesh.surface_set_material(0, _cloth_mat)
	var flap := RigidBody3D.new()
	flap.name = "ShellFlap"
	flap.top_level = true
	flap.mass = 0.08
	flap.continuous_cd = true
	flap.collision_layer = GIB_LAYER
	flap.collision_mask = WORLD_LAYER
	add_child(flap)
	flap.add_to_group(&"gore_shell_flap")
	flap.global_position = hit_pos + n * 0.02
	flap.global_basis = Basis(t, n, b)
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	flap.add_child(visual)
	flap.apply_impulse(n * 0.7 + Vector3.UP * 0.25)
	flap.apply_torque_impulse(Vector3(randf_range(-0.4, 0.4), randf_range(-0.4, 0.4), randf_range(-0.4, 0.4)))


func _build_chest_pool() -> void:
	var host: Part = null
	for part in _parts:
		if part.part_name.to_lower() == "torso1up":
			host = part
			break
	if host == null:
		return
	var sphere := SphereMesh.new()
	sphere.radius = 0.11
	sphere.height = 0.16
	sphere.radial_segments = 14
	sphere.rings = 8
	var mi := MeshInstance3D.new()
	mi.name = "ChestBlood"
	mi.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.34, 0.01, 0.016, 0.92)
	mat.roughness = 0.05
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	host.body.add_child(mi)
	mi.position = Vector3(0.0, 0.02, 0.045)
	mi.scale = Vector3(0.04, 0.02, 0.04)
	_pool = mi
	_pool_part = host


func _add_chest_blood(amount: float) -> void:
	_fill = minf(1.0, _fill + amount)
	_update_pool()


func _update_pool() -> void:
	if _pool == null or not is_instance_valid(_pool):
		return
	_pool.visible = _fill > 0.04
	var width := lerpf(0.18, 1.05, _fill)
	_pool.scale = Vector3(width, lerpf(0.08, 0.78, _fill), width * 0.82)


func _is_internal(part_name: String) -> bool:
	var key := part_name.to_lower()
	return key.contains("bone") or key.contains("eye") or key.contains("brain")


func _world_aabb(root: Node) -> AABB:
	var box := AABB()
	var started := false
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var piece: AABB = mi.global_transform * mi.mesh.get_aabb()
		if not started:
			box = piece
			started = true
		else:
			box = box.merge(piece)
	return box


func _aabb_volume(box: AABB) -> float:
	return absf(box.size.x * box.size.y * box.size.z)


class SkeletonGorePart extends RigidBody3D:
	var owner_body: SkeletonGoreBody
	var part: Part

	func receive_visceral_hit(
		hit_pos: Vector3,
		hit_normal: Vector3,
		shot_dir: Vector3,
		damage: float,
		impulse: float,
		_kind: StringName = &"pierce"
	) -> void:
		if owner_body != null and is_instance_valid(owner_body):
			owner_body.receive_part_hit(part, hit_pos, hit_normal, shot_dir, damage, impulse)

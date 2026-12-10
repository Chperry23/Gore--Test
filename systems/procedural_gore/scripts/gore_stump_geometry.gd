class_name GoreStumpGeometry
extends RefCounted

## Owns the cut-cover meshes: skinned body caps, retained stump bowls, interior
## fill and the interior clipping the neck hole looks through. The facade
## supplies the rig and the current bone-pose callable; this class owns only
## geometry. The plane cut itself lives in `GoreMeshSplitter`.

## A shallow plug read as a red layer lying in the opening. The bowl is deep
## enough that its rim band is a wall into the body rather than a disc.
const STUMP_CAP_DEPTH := 0.06

var _scene_root: Node3D
var _skeleton: Skeleton3D
var _mesh_instance: MeshInstance3D
var _material: Material
var _current_pose: Callable
var _attachment_bones: Dictionary
var _radius_by_region: Dictionary
var _radius_by_bone: Dictionary
var _stump_scale: float
var _stump_builder: GoreStumpBuilder
## The base-meat chunks are the spawned gib blobs, built on the first limb
## sever so a scene that never severs a limb loads no chunk meshes.
var _chunk_builder: GoreGibBuilder = null
var _stumps: Array[Node3D] = []
var _body_caps: Array[MeshInstance3D] = []
var _interior_cores: Array[Dictionary] = []
## Heart, lungs and ribs. Hidden until a torso hit, hidden again on a burst.
## They are meshes on the bone pose, not launched gibs.
var _organ_shells: Array[Dictionary] = []
var _organ_material: Material
var _organs_placed := false
## Cap and interior policy supplied by the profile. Empty keeps the shipped
## Mixamo values, so a scene without a profile is unchanged.
var _interior_fill_specs: Array = []
var _stump_policy_override: Dictionary = {}


func _init(
	scene_root: Node3D,
	skeleton: Skeleton3D,
	mesh_instance: MeshInstance3D,
	material: Material,
	current_pose: Callable,
	attachment_bones: Dictionary,
	radius_by_region: Dictionary,
	radius_by_bone: Dictionary,
	stump_radius_scale: float,
	interior_fills: Array = [],
	stump_policy_override: Dictionary = {}
) -> void:
	_scene_root = scene_root
	_skeleton = skeleton
	_mesh_instance = mesh_instance
	_material = material
	_current_pose = current_pose
	_attachment_bones = attachment_bones
	_radius_by_region = radius_by_region
	_radius_by_bone = radius_by_bone
	_stump_scale = stump_radius_scale
	_interior_fill_specs = interior_fills
	_stump_policy_override = stump_policy_override
	_stump_builder = GoreStumpBuilder.new(material)


func clear() -> void:
	for stump in _stumps:
		if is_instance_valid(stump):
			stump.free()
	_stumps.clear()
	for cap in _body_caps:
		if is_instance_valid(cap):
			cap.free()
	_body_caps.clear()
	for entry in _interior_cores:
		var core: MeshInstance3D = entry.get("mesh")
		if core != null and is_instance_valid(core):
			core.free()
	_interior_cores.clear()
	_free_organ_shells()


func add_skinned_body_cap(cap_mesh: ArrayMesh, region: StringName) -> void:
	_add_skinned_body_cap(cap_mesh, region)


func add_interior_fill() -> void:
	_add_interior_fill()


func sync_interior_fill() -> void:
	_sync_interior_fill()


func seat_organ_shell(organ_material: Material) -> void:
	_organ_material = organ_material
	_free_organ_shells()
	if _skeleton == null:
		return
	if _chunk_builder == null:
		_chunk_builder = GoreGibBuilder.new()
	var heart := _chunk_builder.build_heart()
	var lungs := _chunk_builder.build_lungs()
	var rib := _chunk_builder.build_rib()
	_add_organ_shell("Heart", "Spine2", heart.get("mesh"), Vector3(0.55, 0.55, 0.55))
	_add_organ_shell("Lungs", "Spine1", lungs.get("mesh"), Vector3(0.62, 0.42, 0.50))
	_add_organ_shell("Ribs", "Spine1", rib.get("mesh"), Vector3(0.70, 0.70, 0.70))
	_add_organ_shell("RibsLower", "Spine2", rib.get("mesh"), Vector3(0.55, 0.55, 0.55))


## First torso hit. The shells sit just inside the wound, in bone space, and
## stay hidden again until the next reveal. A second wound does not move them.
func reveal_organs_at(hit_position: Vector3, hit_normal: Vector3) -> void:
	if _organ_shells.is_empty():
		seat_organ_shell(_organ_material)
	if not _organs_placed:
		var inward := -hit_normal
		if inward.length_squared() < 0.000001:
			inward = Vector3.FORWARD
		inward = inward.normalized()
		_place_organ("Heart", hit_position + inward * 0.02)
		_place_organ("Lungs", hit_position + inward * 0.04 + Vector3.UP * 0.015)
		_place_organ("Ribs", hit_position + inward * 0.025 + Vector3.RIGHT * 0.03)
		_place_organ("RibsLower", hit_position + inward * 0.03 + Vector3.LEFT * 0.025)
		_organs_placed = true
	for entry in _organ_shells:
		entry["shown"] = true
	sync_organ_shell()


func hide_organ_shell() -> void:
	for entry in _organ_shells:
		entry["shown"] = false
		var node: MeshInstance3D = entry.get("mesh")
		if node != null and is_instance_valid(node):
			node.visible = false


func hide_core_for_bone(bone_name: String) -> void:
	if _skeleton == null:
		return
	var bone_idx := _skeleton.find_bone(bone_name)
	if bone_idx < 0:
		return
	for entry in _interior_cores:
		if int(entry.get("bone_idx", -1)) != bone_idx:
			continue
		entry["hidden"] = true
		var core: MeshInstance3D = entry.get("mesh")
		if core != null and is_instance_valid(core):
			core.visible = false


func sync_organ_shell() -> void:
	if _skeleton == null:
		return
	for entry in _organ_shells:
		var node: MeshInstance3D = entry.get("mesh")
		if node == null or not is_instance_valid(node):
			continue
		if not bool(entry.get("shown", false)):
			node.visible = false
			continue
		node.visible = true
		var pose: Transform3D = _current_pose.call(int(entry["bone_idx"]))
		var world: Transform3D = _skeleton.global_transform * pose
		var basis: Basis = world.basis.orthonormalized()
		var size: Vector3 = entry["size"]
		var offset: Vector3 = entry.get("offset", Vector3.ZERO)
		node.global_transform = Transform3D(basis.scaled(size), world.origin + basis * offset)


func _add_organ_shell(shell_name: String, bone_name: String, mesh: Mesh, size: Vector3) -> void:
	if mesh == null:
		return
	var bone_idx := _skeleton.find_bone(bone_name)
	if bone_idx < 0:
		return
	var node := MeshInstance3D.new()
	node.name = "OrganShell_" + shell_name
	node.mesh = mesh
	node.material_override = _organ_material if _organ_material != null else _material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = false
	_scene_root.add_child(node)
	_organ_shells.append({
		"name": shell_name,
		"mesh": node,
		"bone_idx": bone_idx,
		"size": size,
		"offset": Vector3.ZERO,
		"shown": false,
	})


func _place_organ(shell_name: String, world_point: Vector3) -> void:
	for entry in _organ_shells:
		if String(entry.get("name", "")) != shell_name:
			continue
		var pose: Transform3D = _current_pose.call(int(entry["bone_idx"]))
		var world: Transform3D = _skeleton.global_transform * pose
		var basis: Basis = world.basis.orthonormalized()
		entry["offset"] = basis.inverse() * (world_point - world.origin)


func _free_organ_shells() -> void:
	for entry in _organ_shells:
		var node: MeshInstance3D = entry.get("mesh")
		if node != null and is_instance_valid(node):
			node.free()
	_organ_shells.clear()
	_organs_placed = false


func cut_frame(region: StringName, sever_root_idx: int) -> Dictionary:
	return _cut_frame(region, sever_root_idx)


func retained_cut_frame(
	region: StringName, sever_root_idx: int, stump_loops: Array = [], plane: Dictionary = {}
) -> Dictionary:
	return _retained_cut_frame(region, sever_root_idx, stump_loops, plane)


func clip_interior_fill(frame: Dictionary) -> void:
	_clip_interior_fill(frame)


func stump_policy(region: StringName) -> Dictionary:
	return _stump_policy(region)


func add_stump(region: StringName, sever_root_idx: int, stump_loops: Array = [], cut_frame: Dictionary = {}) -> void:
	_add_stump(region, sever_root_idx, stump_loops, cut_frame)


## Drops the cut covers whose socket bone left with a larger piece: a torso
## sever takes the chest, so the neck and shoulder sockets belong to that chest
## and a socket left behind would float where the chest used to be. The piece
## that leaves carries its own caps.
func drop_stumps_in_bone_set(bone_set: Dictionary) -> void:
	if _skeleton == null:
		return
	for i in range(_stumps.size() - 1, -1, -1):
		var attachment := _stumps[i]
		if attachment == null or not is_instance_valid(attachment):
			_stumps.remove_at(i)
			continue
		if not bone_set.has(_skeleton.find_bone(String(attachment.bone_name))):
			continue
		attachment.free()
		_stumps.remove_at(i)


func retained_cap_radius(region: StringName, fallback: float) -> float:
	return _retained_cap_radius(region, fallback)


func _add_skinned_body_cap(cap_mesh: ArrayMesh, region: StringName) -> void:
	if _mesh_instance == null or _skeleton == null or _mesh_instance.skin == null:
		return
	var cap_instance := MeshInstance3D.new()
	cap_instance.name = "SkinnedCutCap_" + String(region)
	cap_instance.mesh = cap_mesh
	cap_instance.skin = _mesh_instance.skin
	cap_instance.transform = _mesh_instance.transform
	_skeleton.add_child(cap_instance)
	# The cap is a child of the same Skeleton3D as the retained body mesh, so
	# its custom bind data uses the exact same skin and _skeleton update.
	cap_instance.skeleton = NodePath("..")
	_body_caps.append(cap_instance)


func _add_interior_fill() -> void:
	if _skeleton == null or _material == null:
		return
	for entry in _interior_cores:
		var old_core: MeshInstance3D = entry.get("mesh")
		if old_core != null and is_instance_valid(old_core):
			old_core.queue_free()
	_interior_cores.clear()
	# Cores only block the hollow shell's far wall through a cut. The upper
	# chest core stays below the neck rim: it fills both shoulder openings
	# without poking through the neck cup.
	var specs := _interior_fill_specs
	if specs.is_empty():
		specs = [
			{
				"bone": "Spine2",
				"size": Vector3(0.110, 0.050, 0.090),
				"offset": Vector3.ZERO,
			},
			{"bone": "Spine1", "size": Vector3(0.115, 0.140, 0.095)},
			{"bone": "Hips", "size": Vector3(0.110, 0.090, 0.095)},
		]
	for spec in specs:
		var bone_idx := _skeleton.find_bone(String(spec["bone"]))
		if bone_idx < 0:
			continue
		var core := MeshInstance3D.new()
		core.name = "InteriorCore_" + String(spec["bone"])
		var sphere := SphereMesh.new()
		sphere.radius = 1.0
		sphere.height = 2.0
		sphere.radial_segments = 16
		sphere.rings = 8
		core.mesh = sphere
		core.material_override = _material
		# The core is never the visible surface from outside the shirt; it only
		# has to block the hollow shell's far wall through a cut.
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_scene_root.add_child(core)
		_interior_cores.append(
			{"mesh": core, "bone_idx": bone_idx, "size": spec["size"]}
		)
	_sync_interior_fill()


## Keeps the meat cores seated on the chest, spine and pelvis. The shirt is
## skinned and deforms with the ragdoll, so the cores follow the same visual
## bone pose the body mesh uses rather than the physics bodies.
func _sync_interior_fill() -> void:
	if _skeleton == null:
		return
	for entry in _interior_cores:
		var core: MeshInstance3D = entry["mesh"]
		if core == null:
			continue
		# A cut opens the chest: a core above the sever plane would be the
		# pale blob seen through the neck hole, so it is hidden, and one that
		# spans the plane is squashed to its part below (see
		# `_clip_interior_fill`).
		if bool(entry.get("hidden", false)):
			core.visible = false
			continue
		core.visible = true
		var pose: Transform3D = _current_pose.call(int(entry["bone_idx"]))
		var world: Transform3D = _skeleton.global_transform * pose
		var size: Vector3 = entry["size"]
		var basis: Basis = world.basis.orthonormalized()
		var offset: Vector3 = entry.get("offset", Vector3.ZERO)
		var squash := float(entry.get("squash", 1.0))
		core.global_transform = Transform3D(
			basis.scaled(size * squash), world.origin + basis * offset
		)


## Hides the meat cores the cut opened. The neck hole looks straight down at
## the chest core, so a core whose top is above the sever plane is exactly the
## pale blob in the neck shot: it is hidden instead of poking through the hole.
## A core that spans the plane is squashed so its top meets the plane, which
## keeps both shoulder openings filled without a blob above the cut.
func _clip_interior_fill(frame: Dictionary) -> void:
	if _skeleton == null or frame.is_empty():
		return
	var center: Vector3 = frame.get("center_world", Vector3.ZERO)
	var axis: Vector3 = frame.get("axis_world", Vector3.UP)
	if axis.length_squared() < 0.000001:
		return
	axis = axis.normalized()
	for entry in _interior_cores:
		var core: MeshInstance3D = entry.get("mesh")
		if core == null or not is_instance_valid(core) or core.mesh == null:
			continue
		var pose: Transform3D = _current_pose.call(int(entry["bone_idx"]))
		var world: Transform3D = _skeleton.global_transform * pose
		var size: Vector3 = entry["size"]
		var basis: Basis = world.basis.orthonormalized()
		var offset: Vector3 = entry.get("offset", Vector3.ZERO)
		var core_center: Vector3 = world.origin + basis * offset
		# Support of the ellipsoid along the cut normal.
		var extent := ((basis.scaled(size)).transposed() * axis).length()
		var along := (core_center - center).dot(axis)
		if along - extent > 0.0 and extent > 0.0:
			entry["hidden"] = true
			entry.erase("squash")
			continue
		entry["hidden"] = false
		if along + extent > 0.0 and extent > 0.0001:
			# Scale so the top meets the plane exactly.
			entry["squash"] = clampf(-along / extent, 0.0, 1.0)
		else:
			entry["squash"] = 1.0
	_sync_interior_fill()


## The sever plane the splitter cuts at: the root joint's origin with the
## parent-to-root axis as outward normal. This is geometry only; the opening
## radius and the cap policy come from the cut loops afterwards.
func _cut_frame(region: StringName, sever_root_idx: int) -> Dictionary:
	var attachment_bone := String(_attachment_bones.get(String(region), ""))
	var parent_idx := _skeleton.find_bone(attachment_bone)
	if parent_idx < 0:
		return {}
	var root_pose: Transform3D = _current_pose.call(sever_root_idx)
	var parent_pose: Transform3D = _current_pose.call(parent_idx)
	var axis_local: Vector3 = (root_pose.origin - parent_pose.origin)
	if axis_local.length_squared() < 0.0001:
		axis_local = Vector3.UP
	else:
		axis_local = axis_local.normalized()
	var axis_world: Vector3 = (_skeleton.global_transform.basis * axis_local).normalized()
	return {
		"attachment_bone": attachment_bone,
		"parent_idx": parent_idx,
		"axis_local": axis_local,
		"axis_world": axis_world,
		"center_world": _skeleton.global_transform * root_pose.origin,
	}


func _retained_cut_frame(
	region: StringName, sever_root_idx: int, stump_loops: Array = [], plane: Dictionary = {}
) -> Dictionary:
	var attachment_bone := String(_attachment_bones.get(String(region), ""))
	var parent_idx := _skeleton.find_bone(attachment_bone)
	if parent_idx < 0:
		return {}
	var root_pose: Transform3D = _current_pose.call(sever_root_idx)
	var parent_pose: Transform3D = _current_pose.call(parent_idx)
	var axis_local: Vector3 = (root_pose.origin - parent_pose.origin).normalized()
	if axis_local.length_squared() < 0.0001:
		axis_local = Vector3.UP
	var axis_world: Vector3 = (_skeleton.global_transform.basis * axis_local).normalized()
	# The cut boundary is the real opening. Use all of its points, not the
	# average of two loop centres: the head's side seams can average off-centre.
	var center_world: Vector3 = _skeleton.global_transform * root_pose.origin
	# The dish must be built around the plane the splitter actually cut, or the
	# cap and the mesh edge would be two different openings.
	if not plane.is_empty():
		axis_world = plane.get("axis_world", axis_world)
		axis_local = plane.get("axis_local", axis_local)
		center_world = plane.get("center_world", center_world)
	if not stump_loops.is_empty():
		var point_sum := Vector3.ZERO
		var point_count := 0
		for loop in stump_loops:
			var points: PackedVector3Array = loop.get("points", PackedVector3Array())
			for point in points:
				point_sum += point
				point_count += 1
		if point_count > 0:
			center_world = point_sum / float(point_count)
	# The cut boundary loop is the real opening: it measures the garment and
	# flesh the plane crossed, which is what the cover has to fill. A radius
	# from the region tables alone (the head collider, the Hips capsule) is wider
	# than the neck or the thigh, and a cover of that size at the joint stands
	# proud of the sloping shirt or trouser surface as a plate.
	var loop_radius := 0.0
	var loop_point_count := 0
	var loop_center := center_world
	for loop in stump_loops:
		var points: PackedVector3Array = loop.get("points", PackedVector3Array())
		if points.is_empty():
			continue
		var loop_sum := Vector3.ZERO
		for point in points:
			loop_sum += point
		var candidate_center: Vector3 = loop_sum / float(points.size())
		var candidate_radius := 0.0
		for point in points:
			var loop_offset: Vector3 = point - candidate_center
			candidate_radius = maxf(
				candidate_radius, (loop_offset - axis_world * loop_offset.dot(axis_world)).length()
			)
			loop_point_count += 1
		# A collar or sleeve ring crosses the cut wider than the flesh does;
		# the cover is the flesh opening, so the smallest loop that still
		# spans the region's own radius is the neck or the arm, not the
		# garment rung around it. Taking the widest loop was a plate over
		# the collar and a pelvis-sized bowl at the hip.
		var minimum := maxf(
			float(_radius_by_region.get(String(region), 0.07)) * 0.5, 0.02
		)
		if candidate_radius >= minimum and (loop_radius <= 0.0 or candidate_radius < loop_radius):
			loop_radius = candidate_radius
			loop_center = candidate_center
	if loop_point_count == 0:
		loop_radius = 0.0
	if loop_radius > 0.0:
		center_world = loop_center
	var region_radius := float(_radius_by_region.get(String(region), 0.07))
	# A loopless cut falls back to the limb's own collider (LeftArm, LeftUpLeg),
	# not the parent body's capsule: the chest and pelvis are wider than the
	# armhole and the hip, and a cover sized from them stood outside the joint.
	var fallback_radius := minf(
		float(_radius_by_bone.get(attachment_bone, region_radius)), region_radius
	)
	# The torn seam loop measures the opening the cut left; the joint's collider
	# only bounds it. The floor keeps a loop measured short from becoming a cup
	# inside the trouser opening, and the ceiling a quarter wider keeps a stray
	# loop from drawing a pelvis-sized plate. The neckline is the one region
	# whose flesh is wider than its loop, so the head uses the Neck collider as
	# its band instead.
	var root_bone := _skeleton.get_bone_name(sever_root_idx)
	var joint_radius := maxf(
		region_radius, float(_radius_by_bone.get(root_bone, region_radius))
	)
	var floor_radius := joint_radius
	var ceiling_radius := joint_radius * 1.25
	if region == &"head":
		var neck_radius := float(_radius_by_bone.get("Neck", 0.05))
		floor_radius = neck_radius * 0.9
		ceiling_radius = neck_radius * 1.7
	var world_radius := clampf(
		loop_radius if loop_radius > 0.0 else fallback_radius, floor_radius, ceiling_radius
	)
	# `stump_radius_scale` only widens a cover with no measured loop: the
	# measured opening is already the edge the cut left, and inflating it is what
	# put the neck cover over the collar instead of inside it.
	if loop_radius <= 0.0:
		world_radius *= _stump_scale
	var skeleton_scale := _skeleton.global_transform.basis.get_scale().x
	return {
		"attachment_bone": attachment_bone,
		"parent_idx": parent_idx,
		"axis_local": axis_local,
		"axis_world": axis_world,
		"center_world": center_world,
		"world_radius": world_radius,
		"local_radius": world_radius / maxf(skeleton_scale, 0.0001),
	}

## The cut-cover shape. The dish is the only cover: the head leaves with the
## neck and the arm with the shoulder, so the cut lands inside the chest and
## the opening the player sees is the garment's own seam. `sink` seats the rim
## behind the cut plane and `depth` is the bowl depth in metres; the radius is
## the measured opening, so no scale factor widens it past the edge the cut
## left.
func _stump_policy(region: StringName) -> Dictionary:
	var policy := {}
	if String(region) == "head":
		# Keep the dish at the neck opening: wider chest fallback loops would
		# turn the socket into a chest plate. The bowl is deep enough that the
		# collar looks down into a cavity instead of at a lid level with the
		# base of the neck, and the flesh bowl is the head's own cover.
		policy = {"sink": 0.020, "depth": 0.045, "skinned_cap": false}
	else:
		# A rim level with the armhole was a disc edge-on from the front and
		# read as a flat red plate, so the whole bowl sits inside the body.
		policy = {"sink": 0.020, "depth": STUMP_CAP_DEPTH, "skinned_cap": true}
	var kind := "head" if String(region) == "head" else "limb"
	var override: Dictionary = _stump_policy_override.get(kind, {})
	if override.is_empty():
		return policy
	# A profile overrides the seat and the fill, never the opening radius.
	var merged: Dictionary = policy.duplicate()
	merged.merge(override, true)
	return merged


## Three chunks kept where the limb was torn off instead of thrown. The bowl
## alone is still one cut surface, so a bare opening reads as a red layer
## inside the skin; the spawned gib blobs (0.05–0.10 m) seated on the ring at
## 0.80–1.00 of `radius_world` cover the opening with solid meat still
## connecting the limb base to the body. They are children of the socket's
## BoneAttachment3D, so they follow the torso and `clear()` frees them with
## the stump; they are visuals, not physics bodies, so they stay at the base.
func _add_base_meat(
	attachment: BoneAttachment3D,
	center_world: Vector3,
	axis_world: Vector3,
	radius_world: float
) -> void:
	if attachment == null or radius_world <= 0.0:
		return
	if axis_world.length_squared() < 0.000001:
		return
	if _chunk_builder == null:
		_chunk_builder = GoreGibBuilder.new()
	var to_local := attachment.global_transform.affine_inverse()
	var skeleton_scale := maxf(attachment.global_transform.basis.get_scale().x, 0.0001)
	var normal := (to_local.basis * axis_world).normalized()
	var tangent := normal.cross(Vector3.UP)
	if tangent.length_squared() < 0.0001:
		tangent = normal.cross(Vector3.RIGHT)
	tangent = tangent.normalized()
	var bitangent := normal.cross(tangent).normalized()
	var center := to_local * center_world
	for i in 3:
		var built := _chunk_builder.cached_chunk(i)
		var chunk_mesh: Mesh = built.get("mesh") as Mesh
		if chunk_mesh == null:
			continue
		var base_size := chunk_mesh.get_aabb().size
		var longest := maxf(maxf(base_size.x, base_size.y), base_size.z)
		if longest <= 0.0001:
			continue
		var angle := TAU * float(i) / 3.0 + 0.55 * GoreStumpBuilder.wobble_unit(i * 3.7 + 1.0)
		var direction := tangent * cos(angle) + bitangent * sin(angle)
		# The chunks are the plug over the opening: at 0.80–1.00 of the
		# opening's radius, three of them cover it and the red lining sheet
		# behind it is hidden by solid meat.
		var wanted := radius_world * (0.80 + 0.10 * float(i))
		var chunk_scale := wanted / longest / skeleton_scale
		var tumble := Basis.from_euler(
			Vector3(
				1.4 * GoreStumpBuilder.wobble_unit(i * 5.1 + 2.0),
				1.4 * GoreStumpBuilder.wobble_unit(i * 7.3 + 4.0),
				1.4 * GoreStumpBuilder.wobble_unit(i * 9.7 + 6.0)
			)
		)
		var chunk := MeshInstance3D.new()
		chunk.name = "BaseMeat_%d" % i
		chunk.mesh = chunk_mesh
		chunk.material_override = _material
		chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.transform = Transform3D(
			tumble.scaled(Vector3.ONE * chunk_scale),
			center
			+ direction * (radius_world * 0.35)
			+ normal * (radius_world * 0.10)
		)
		attachment.add_child(chunk)


func _add_stump(
	region: StringName,
	sever_root_idx: int,
	stump_loops: Array = [],
	cut_frame: Dictionary = {}
) -> void:
	var frame := cut_frame
	if frame.is_empty():
		frame = _retained_cut_frame(region, sever_root_idx, stump_loops)
	if frame.is_empty():
		return
	var attachment := BoneAttachment3D.new()
	attachment.name = "Stump_" + String(region)
	attachment.bone_name = String(frame["attachment_bone"])
	_skeleton.add_child(attachment)
	# BoneAttachment3D overwrites its transform with the bone pose on every
	# _skeleton update when override_pose is false. Keep it at that pose and let
	# build_fitted_bowl bake the cut offset into its local vertices.
	var center: Vector3 = frame["center_world"]
	var axis: Vector3 = frame["axis_world"]
	var radius: float = frame["world_radius"]
	var stump: MeshInstance3D = null
	var policy := _stump_policy(region)
	stump = _stump_builder.build_fitted_bowl(
		attachment, center, axis, radius,
		float(policy["depth"]), float(policy["sink"])
	)
	if stump == null:
		var local_axis: Vector3 = frame["axis_local"]
		var local_radius: float = frame["local_radius"]
		stump = _stump_builder.build(local_axis, local_radius)
		stump.name = "StumpPlug"
	# Keep the fallback cover on the same BoneAttachment3D as the skinned cap.
	if stump == null:
		return
	if stump.get_parent() == null:
		attachment.add_child(stump)
	# The arm dish alone cannot reach the shirt's armhole, which sits outboard
	# of the cut plane; a meat funnel from the dish rim to the sleeve edge fills
	# that slit with the cut face instead of the dark room behind the cloth.
	# The base of the limb is where the body was torn away, so meat left
	# there reads as a body still connected. It replaces the flat sleeve
	# rim that used to cover the armhole slot: a 3.5 cm annulus in the cut
	# plane is edge-on from the front and read as a red layer standing in
	# the opening rather than solid meat (see `_add_base_meat`).
	if String(region).ends_with("_arm") or String(region).ends_with("_leg"):
		_add_base_meat(attachment, center, axis, radius)
	# One bowl per cut: the neck's flesh bowl, or the limb bowl widened to the
	# sleeve/hem. The chest and pelvis cores behind it are the only other covers.
	stump.set_meta("gore_region", String(region))
	_stumps.append(attachment)


## The ring must frame the cap that is actually rendered. The fitted bowl carries
## its post-floor world radius; the skinned cap is measured from its local AABB
## and the _skeleton scale. The largest matching cap is the visible opening.
func _retained_cap_radius(region: StringName, fallback: float) -> float:
	var best := 0.0
	var region_name := String(region)
	for node in _scene_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var node_name := String(mi.name)
		if node_name == "FittedCutCap":
			if String(mi.get_meta("gore_region", "")) != region_name:
				continue
		elif not node_name.begins_with("SkinnedCutCap_" + region_name):
			continue
		if mi.has_meta("cap_radius_world"):
			best = maxf(best, float(mi.get_meta("cap_radius_world")))
			continue
		var size := mi.mesh.get_aabb().size
		var scale := mi.global_transform.basis.get_scale()
		best = maxf(best, maxf(size.x * scale.x, size.z * scale.z) * 0.5)
	return best if best > 0.0 else fallback

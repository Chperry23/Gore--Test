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
## Lazy per-region anatomical assemblies (ribs, spine, heart, lungs, viscera,
## limb bone shafts, cranium). Instantiated and shown only when a region takes
## deep Stage 2+ damage or opens via a sever.
var _organ_shells: Array[Dictionary] = []
var _organ_material: Material
var _bone_material: Material
var _cavity_material: StandardMaterial3D
var _organs_placed := false
var _revealed_regions: Dictionary = {}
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


func add_skinned_body_cap(cap_mesh: ArrayMesh, region: StringName, attachment_bone: String = "") -> void:
	_add_skinned_body_cap(cap_mesh, region, attachment_bone)


func add_interior_fill() -> void:
	_add_interior_fill()


func sync_interior_fill() -> void:
	_sync_interior_fill()


func set_anatomy_materials(organ_material: Material, bone_material: Material) -> void:
	_organ_material = organ_material
	_bone_material = bone_material


func seat_organ_shell(organ_material: Material, bone_material: Material = null) -> void:
	_organ_material = organ_material
	if bone_material != null:
		_bone_material = bone_material
	_free_organ_shells()


## Reveals the anatomical bone/organ assembly for any body region (arms, legs,
## torso, head). Built lazily on first deep wound so intact regions pay zero
## draw calls.
func reveal_region_anatomy(
	region: StringName,
	_bone_name: StringName = &"",
	hit_position: Vector3 = Vector3.ZERO,
	hit_normal: Vector3 = Vector3.ZERO
) -> void:
	if _skeleton == null:
		return
	var key := String(region)
	if not _revealed_regions.has(key):
		_revealed_regions[key] = true
		if _chunk_builder == null:
			_chunk_builder = GoreGibBuilder.new()
		match key:
			"torso":
				_build_torso_anatomy(hit_position, hit_normal)
			"left_arm":
				_build_limb_anatomy(key, "LeftArm", "LeftForeArm", "LeftHand", 0.014, 0.011)
			"right_arm":
				_build_limb_anatomy(key, "RightArm", "RightForeArm", "RightHand", 0.014, 0.011)
			"left_leg":
				_build_limb_anatomy(key, "LeftUpLeg", "LeftLeg", "LeftFoot", 0.021, 0.017)
			"right_leg":
				_build_limb_anatomy(key, "RightUpLeg", "RightLeg", "RightFoot", 0.021, 0.017)
			"head":
				_build_head_anatomy()
	for entry in _organ_shells:
		if String(entry.get("region", "")) == key and not bool(entry.get("dropped", false)):
			entry["shown"] = true
	sync_organ_shell()


## Backwards-compatible torso reveal helper.
func reveal_organs_at(hit_position: Vector3, hit_normal: Vector3) -> void:
	reveal_region_anatomy(&"torso", &"Spine2", hit_position, hit_normal)


func _build_torso_anatomy(_hit_position: Vector3, _hit_normal: Vector3) -> void:
	# Keep solid dorsal cavity cores recessed behind the ribcage & organs so
	# open chest/abdomen/back wounds NEVER reveal an empty see-through void.
	recess_core_for_bone("Spine1", Vector3(0.76, 0.88, 0.58), Vector3(0.0, 0.0, -0.022))
	recess_core_for_bone("Spine2", Vector3(0.76, 0.85, 0.58), Vector3(0.0, 0.0, -0.022))
	var bone_mat: Material = _bone_material if _bone_material != null else _material
	var organ_mat: Material = _organ_material if _organ_material != null else _material
	var ribcage := _chunk_builder.build_ribcage()
	var spine := _chunk_builder.build_spine_column()
	var heart := _chunk_builder.build_heart()
	var lungs := _chunk_builder.build_lungs()
	var viscera := _chunk_builder.build_viscera_coils()
	_add_organ_shell("Ribcage", "Spine2", ribcage.get("mesh"), Vector3(0.86, 0.90, 0.80), Vector3(0.0, -0.015, 0.004), bone_mat, "torso")
	_add_organ_shell("SpineColumn", "Spine1", spine.get("mesh"), Vector3(0.92, 0.92, 0.92), Vector3(0.0, 0.02, -0.008), bone_mat, "torso")
	_add_organ_shell("Heart", "Spine2", heart.get("mesh"), Vector3(0.68, 0.68, 0.68), Vector3(-0.020, 0.012, 0.022), organ_mat, "torso")
	_add_organ_shell("Lungs", "Spine2", lungs.get("mesh"), Vector3(0.84, 0.80, 0.72), Vector3(0.0, 0.020, 0.008), organ_mat, "torso")
	_add_organ_shell("Viscera", "Spine", viscera.get("mesh"), Vector3(0.84, 0.82, 0.76), Vector3(0.0, 0.01, 0.010), organ_mat, "torso")
	_organs_placed = true


func _build_limb_anatomy(
	region_key: String,
	upper_bone: String,
	lower_bone: String,
	end_bone: String,
	upper_radius: float,
	lower_radius: float
) -> void:
	var bone_mat: Material = _bone_material if _bone_material != null else _material
	var organ_mat: Material = _organ_material if _organ_material != null else _material
	_add_segment_bone(region_key + "_UpperBone", upper_bone, lower_bone, upper_radius, false, bone_mat, region_key)
	_add_segment_bone(region_key + "_LowerBone", lower_bone, end_bone, lower_radius, true, bone_mat, region_key)
	# Deep red tendon/muscle core nestled right alongside the bone shaft.
	_add_segment_bone(region_key + "_UpperTendon", upper_bone, lower_bone, upper_radius * 0.66, false, organ_mat, region_key, Vector3(upper_radius * 0.50, 0.0, 0.0))


func _build_head_anatomy() -> void:
	var bone_mat: Material = _bone_material if _bone_material != null else _material
	var cranium := _chunk_builder.build_cranium_dome()
	# Seated strictly inside Guard Head-bone local bounds (min -0.094..0.091 X,
	# 0.020..0.255 Y, -0.084..0.143 Z) so the skull never pokes out of the nape
	# or face when intact and only appears through open head wounds.
	_add_organ_shell("Cranium", "Head", cranium.get("mesh"), Vector3(0.76, 0.78, 0.80), Vector3(0.0, 0.142, 0.024), bone_mat, "head")


func revealed_names_for_region(region: StringName) -> Array[String]:
	var out: Array[String] = []
	var key := String(region)
	for entry in _organ_shells:
		if String(entry.get("region", "")) == key and bool(entry.get("shown", false)) and not bool(entry.get("dropped", false)):
			out.append(String(entry.get("name", "")))
	return out


func _add_segment_bone(
	shell_name: String,
	from_bone: String,
	to_bone: String,
	radius: float,
	paired: bool,
	material: Material,
	region_key: String,
	lateral_offset: Vector3 = Vector3.ZERO
) -> void:
	var from_idx := _skeleton.find_bone(from_bone)
	var to_idx := _skeleton.find_bone(to_bone)
	if from_idx < 0 or to_idx < 0:
		return
	var a_world: Vector3 = _skeleton.global_transform * _current_pose.call(from_idx).origin
	var b_world: Vector3 = _skeleton.global_transform * _current_pose.call(to_idx).origin
	var seg_len := clampf(a_world.distance_to(b_world) * 0.86, 0.08, 0.45)
	var built := _chunk_builder.build_limb_bone_shaft(seg_len, radius, paired)
	var mesh: Mesh = built.get("mesh") as Mesh
	if mesh == null:
		return
	var node := MeshInstance3D.new()
	node.name = "Anatomy_" + shell_name
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 2.0
	node.visible = false
	_scene_root.add_child(node)
	_organ_shells.append({
		"name": shell_name,
		"mesh": node,
		"bone_idx": from_idx,
		"child_idx": to_idx,
		"size": Vector3.ONE,
		"offset": lateral_offset,
		"region": region_key,
		"segment": true,
		"shown": false,
		"dropped": false,
	})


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


func recess_core_for_bone(bone_name: String, scale_mult: Vector3, local_offset: Vector3) -> void:
	if _skeleton == null:
		return
	var bone_idx := _skeleton.find_bone(bone_name)
	if bone_idx < 0:
		return
	for entry in _interior_cores:
		if int(entry.get("bone_idx", -1)) != bone_idx:
			continue
		var base_size: Vector3 = entry.get("base_size", entry.get("size", Vector3(0.1, 0.1, 0.1)))
		entry["size"] = Vector3(
			base_size.x * scale_mult.x,
			base_size.y * scale_mult.y,
			base_size.z * scale_mult.z
		)
		entry["offset"] = local_offset
	_sync_interior_fill()


## Marks a seated cavity organ as eviscerated (hiding the static interior shell)
## and returns its exact world position so GoreDummy can spawn the matching
## independent physics GoreGib right where it sat inside the body.
func eviscerate_organ_shell(organ_name: String) -> Dictionary:
	for entry in _organ_shells:
		if String(entry.get("name", "")) != organ_name:
			continue
		if bool(entry.get("dropped", false)):
			return {"found": false}
		var node: MeshInstance3D = entry.get("mesh")
		var pos := Vector3.ZERO
		if node != null and is_instance_valid(node):
			pos = node.global_position
			node.visible = false
		entry["dropped"] = true
		entry["shown"] = false
		return {"found": true, "position": pos}
	return {"found": false}


func sync_organ_shell() -> void:
	if _skeleton == null or _organ_shells.is_empty():
		return
	var skel_xform := _skeleton.global_transform
	for entry in _organ_shells:
		var node: MeshInstance3D = entry.get("mesh")
		if node == null or not is_instance_valid(node):
			continue
		if not bool(entry.get("shown", false)) or bool(entry.get("dropped", false)):
			node.visible = false
			continue
		node.visible = true
		var bone_idx := int(entry["bone_idx"])
		var pose: Transform3D = _current_pose.call(bone_idx)
		var world: Transform3D = skel_xform * pose
		if bool(entry.get("segment", false)):
			var child_idx := int(entry.get("child_idx", -1))
			var child_world: Vector3 = (skel_xform * _current_pose.call(child_idx)).origin
			var seg := child_world - world.origin
			if seg.length_squared() < 0.00001:
				continue
			var dir := seg.normalized()
			var seg_basis := Basis(Quaternion(Vector3.UP, dir))
			var offset: Vector3 = entry.get("offset", Vector3.ZERO)
			var start_pt := world.origin + seg * 0.07 + seg_basis * offset
			node.global_transform = Transform3D(seg_basis, start_pt)
			continue
		var basis: Basis = world.basis.orthonormalized()
		var size: Vector3 = entry["size"]
		var offset: Vector3 = entry.get("offset", Vector3.ZERO)
		node.global_transform = Transform3D(basis.scaled_local(size), world.origin + basis * offset)


func _add_organ_shell(
	shell_name: String,
	bone_name: String,
	mesh: Mesh,
	size: Vector3,
	local_offset: Vector3 = Vector3.ZERO,
	material: Material = null,
	region_key: String = "torso"
) -> void:
	if mesh == null:
		return
	var bone_idx := _skeleton.find_bone(bone_name)
	if bone_idx < 0:
		return
	var node := MeshInstance3D.new()
	node.name = "OrganShell_" + shell_name
	node.mesh = mesh
	node.material_override = material if material != null else (_organ_material if _organ_material != null else _material)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 2.0
	node.visible = false
	_scene_root.add_child(node)
	_organ_shells.append({
		"name": shell_name,
		"mesh": node,
		"bone_idx": bone_idx,
		"size": size,
		"offset": local_offset,
		"region": region_key,
		"segment": false,
		"shown": false,
		"dropped": false,
	})


func _free_organ_shells() -> void:
	for entry in _organ_shells:
		var node: MeshInstance3D = entry.get("mesh")
		if node != null and is_instance_valid(node):
			node.free()
	_organ_shells.clear()
	_revealed_regions.clear()
	_organs_placed = false


func cut_frame(region: StringName, sever_root_idx: int, attachment_override: String = "") -> Dictionary:
	return _cut_frame(region, sever_root_idx, attachment_override)


func retained_cut_frame(
	region: StringName,
	sever_root_idx: int,
	stump_loops: Array = [],
	plane: Dictionary = {},
	attachment_override: String = ""
) -> Dictionary:
	return _retained_cut_frame(region, sever_root_idx, stump_loops, plane, attachment_override)


func clip_interior_fill(frame: Dictionary, region: StringName = &"") -> void:
	if region != &"" and region != &"head" and region != &"torso":
		return
	_clip_interior_fill(frame)


func stump_policy(region: StringName) -> Dictionary:
	return _stump_policy(region)


func add_stump(
	region: StringName,
	sever_root_idx: int,
	stump_loops: Array = [],
	cut_frame: Dictionary = {},
	attachment_override: String = ""
) -> void:
	_add_stump(region, sever_root_idx, stump_loops, cut_frame, attachment_override)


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
	for i in range(_body_caps.size() - 1, -1, -1):
		var cap := _body_caps[i]
		if cap == null or not is_instance_valid(cap):
			_body_caps.remove_at(i)
			continue
		var attach_name := String(cap.get_meta(&"attach_bone", ""))
		if attach_name != "" and bone_set.has(_skeleton.find_bone(attach_name)):
			cap.free()
			_body_caps.remove_at(i)
	for entry in _organ_shells:
		var b_idx := int(entry.get("bone_idx", -1))
		var c_idx := int(entry.get("child_idx", -1))
		if bone_set.has(b_idx) or (c_idx >= 0 and bone_set.has(c_idx)):
			entry["dropped"] = true
			entry["shown"] = false
			var node: MeshInstance3D = entry.get("mesh")
			if node != null and is_instance_valid(node):
				node.visible = false


func retained_cap_radius(region: StringName, fallback: float) -> float:
	return _retained_cap_radius(region, fallback)


func _add_skinned_body_cap(cap_mesh: ArrayMesh, region: StringName, attachment_bone: String = "") -> void:
	if _mesh_instance == null or _skeleton == null or _mesh_instance.skin == null:
		return
	var cap_instance := MeshInstance3D.new()
	cap_instance.name = "SkinnedCutCap_" + String(region)
	cap_instance.mesh = cap_mesh
	cap_instance.skin = _mesh_instance.skin
	cap_instance.transform = _mesh_instance.transform
	cap_instance.extra_cull_margin = 16384.0
	if attachment_bone != "":
		cap_instance.set_meta(&"attach_bone", attachment_bone)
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
	# Solid meat cores back the hollow shell's far wall through cuts and open
	# wounds (chest, abdomen, pelvis). The upper chest core stays below the neck
	# rim so it fills shoulder openings without poking through the neck cup.
	var specs := _interior_fill_specs
	if specs.is_empty():
		specs = [
			{
				"bone": "Spine2",
				"size": Vector3(0.110, 0.050, 0.090),
				"offset": Vector3.ZERO,
			},
			{"bone": "Spine1", "size": Vector3(0.115, 0.140, 0.095)},
			{"bone": "Spine", "size": Vector3(0.105, 0.090, 0.082)},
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
		core.material_override = _cavity_backing_material()
		# The core is never the visible surface from outside the shirt; it only
		# has to block the hollow shell's far wall through a cut or wound.
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		core.extra_cull_margin = 2.0
		_scene_root.add_child(core)
		_interior_cores.append(
			{
				"mesh": core,
				"bone_idx": bone_idx,
				"size": spec["size"],
				"base_size": spec["size"],
				"offset": spec.get("offset", Vector3.ZERO),
			}
		)
	_sync_interior_fill()


func _cavity_backing_material() -> Material:
	if _cavity_material == null:
		_cavity_material = StandardMaterial3D.new()
		_cavity_material.albedo_color = Color(0.11, 0.013, 0.011, 1.0)
		_cavity_material.roughness = 0.64
		_cavity_material.metallic = 0.0
		_cavity_material.metallic_specular = 0.16
		_cavity_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _cavity_material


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
			basis.scaled_local(size * squash), world.origin + basis * offset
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
		var extent := ((basis.scaled_local(size)).transposed() * axis).length()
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
func _cut_frame(region: StringName, sever_root_idx: int, attachment_override: String = "") -> Dictionary:
	var attachment_bone := (
		attachment_override
		if attachment_override != ""
		else String(_attachment_bones.get(String(region), ""))
	)
	var parent_idx := _skeleton.find_bone(attachment_bone)
	if parent_idx < 0:
		parent_idx = _skeleton.get_bone_parent(sever_root_idx)
		if parent_idx < 0:
			return {}
		attachment_bone = String(_skeleton.get_bone_name(parent_idx))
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
	region: StringName,
	sever_root_idx: int,
	stump_loops: Array = [],
	plane: Dictionary = {},
	attachment_override: String = ""
) -> Dictionary:
	var attachment_bone := (
		attachment_override
		if attachment_override != ""
		else String(_attachment_bones.get(String(region), ""))
	)
	var parent_idx := _skeleton.find_bone(attachment_bone)
	if parent_idx < 0:
		parent_idx = _skeleton.get_bone_parent(sever_root_idx)
		if parent_idx < 0:
			return {}
		attachment_bone = String(_skeleton.get_bone_name(parent_idx))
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
		# Seat compact meat chunks strictly inside the recessed bowl so they
		# add organic wet depth without bulging outside the sleeve/trouser hem.
		var wanted := radius_world * (0.36 + 0.06 * float(i))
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
		chunk.extra_cull_margin = 2.0
		chunk.transform = Transform3D(
			tumble.scaled(Vector3.ONE * chunk_scale),
			center
			+ direction * (radius_world * 0.16)
			- normal * (radius_world * 0.12)
		)
		attachment.add_child(chunk)


func _add_stump(
	region: StringName,
	sever_root_idx: int,
	stump_loops: Array = [],
	cut_frame: Dictionary = {},
	attachment_override: String = ""
) -> void:
	var frame := cut_frame
	if frame.is_empty():
		frame = _retained_cut_frame(region, sever_root_idx, stump_loops, {}, attachment_override)
	if frame.is_empty():
		return
	var attachment := BoneAttachment3D.new()
	attachment.name = "Stump_" + String(region)
	attachment.bone_name = String(frame["attachment_bone"])
	_skeleton.add_child(attachment)
	var parent_idx := int(frame.get("parent_idx", -1))
	if parent_idx >= 0:
		attachment.transform = _current_pose.call(parent_idx)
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
	stump.extra_cull_margin = 2.0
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
	if _bone_material != null and (
		String(region).ends_with("_arm")
		or String(region).ends_with("_leg")
		or region == &"head"
	):
		_add_protruding_bone_stub(attachment, center, axis, radius, region)
	# One bowl per cut: the neck's flesh bowl, or the limb bowl widened to the
	# sleeve/hem. The chest and pelvis cores behind it are the only other covers.
	stump.set_meta("gore_region", String(region))
	_stumps.append(attachment)


## Splintered ivory bone stub emerging slightly from the recessed wet meat bowl
## on a severed stump (cervical spine at neck, humerus/femur at limbs).
func _add_protruding_bone_stub(
	attachment: BoneAttachment3D,
	center_world: Vector3,
	axis_world: Vector3,
	radius_world: float,
	region: StringName
) -> void:
	if attachment == null or radius_world <= 0.0 or axis_world.length_squared() < 0.000001:
		return
	if _chunk_builder == null:
		_chunk_builder = GoreGibBuilder.new()
	var built := _chunk_builder.build_broken_bone_stub()
	var stub_mesh: Mesh = built.get("mesh") as Mesh
	if stub_mesh == null:
		return
	var to_local := attachment.global_transform.affine_inverse()
	var skeleton_scale := maxf(attachment.global_transform.basis.get_scale().x, 0.0001)
	var normal := (to_local.basis * axis_world).normalized()
	var local_center := to_local * center_world
	var bone_r := clampf(radius_world * (0.28 if region == &"head" else 0.24), 0.009, 0.022) / skeleton_scale
	var bone_len := clampf(radius_world * (0.55 if region == &"head" else 0.72), 0.022, 0.048) / skeleton_scale
	var stub := MeshInstance3D.new()
	stub.name = "BoneStub_" + String(region)
	stub.mesh = stub_mesh
	stub.material_override = _bone_material
	stub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stub.extra_cull_margin = 2.0
	var basis := Basis(Quaternion(Vector3.UP, normal))
	# Seat base inside the recessed bowl so the jagged tip just peeks past the rim.
	stub.transform = Transform3D(
		basis.scaled_local(Vector3(bone_r, bone_len, bone_r)),
		local_center - normal * (bone_len * 0.45)
	)
	attachment.add_child(stub)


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

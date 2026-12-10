class_name VisceralAnatomyModel
extends RefCounted

## Fits the textured anatomy model (`skeleton_gore_model.glb`) inside a guard's
## skinned body: the ribcage with its lungs and heart, the gut and pelvis, the
## skull and brain, and every limb's muscle and bone. Each part is fitted once
## in the guard's bind space and then rides one bone rigidly.
##
## Model space is the glTF `skeleton` node: centimetres, +Y up, +Z forward and
## +X the body's left. A limb part is fitted along the guard's own bone segment
## and scaled across so its muscle sits just inside the sleeve. A trunk or head
## part is fitted into the box of the guard's own zone shell, so nothing sits
## outside the clothes.

const MODEL_PATH := "res://skeleton_gore_model.glb"
const MODEL_ROOT := "skeleton"

## [model part, kind, zone, guard bone, guard distal bone, model joint node, model distal joint node]
## A zone's muscle comes before its bone: the bone takes the muscle's cross scale.
const LIMB_PARTS := [
	["Leftarm", "muscle", &"left_upper_arm", "LeftArm", "LeftForeArm", "Leftarm", "LeftForearm"],
	["LarmBone", "bone", &"left_upper_arm", "LeftArm", "LeftForeArm", "Leftarm", "LeftForearm"],
	["LeftForearm", "muscle", &"left_forearm", "LeftForeArm", "LeftHand", "LeftForearm", "lefthand"],
	["LforearmBone", "bone", &"left_forearm", "LeftForeArm", "LeftHand", "LeftForearm", "lefthand"],
	["Rightarm", "muscle", &"right_upper_arm", "RightArm", "RightForeArm", "Rightarm", "RightForearm"],
	["RarmBone", "bone", &"right_upper_arm", "RightArm", "RightForeArm", "Rightarm", "RightForearm"],
	["RightForearm", "muscle", &"right_forearm", "RightForeArm", "RightHand", "RightForearm", "Righthand"],
	["RforearmBone", "bone", &"right_forearm", "RightForeArm", "RightHand", "RightForearm", "Righthand"],
	["L_leg", "muscle", &"left_thigh", "LeftUpLeg", "LeftLeg", "L_leg", "L_lowerleg"],
	["L_legbone", "bone", &"left_thigh", "LeftUpLeg", "LeftLeg", "L_leg", "L_lowerleg"],
	["L_lowerleg", "muscle", &"left_shin", "LeftLeg", "LeftFoot", "L_lowerleg", "L_foot"],
	["L_leglowerBone", "bone", &"left_shin", "LeftLeg", "LeftFoot", "L_lowerleg", "L_foot"],
	["Rleg", "muscle", &"right_thigh", "RightUpLeg", "RightLeg", "Rleg", "Rlowerleg"],
	["Rlegbone", "bone", &"right_thigh", "RightUpLeg", "RightLeg", "Rleg", "Rlowerleg"],
	["Rlowerleg", "muscle", &"right_shin", "RightLeg", "RightFoot", "Rlowerleg", "R_foot"],
	["RlowerlegBone", "bone", &"right_shin", "RightLeg", "RightFoot", "Rlowerleg", "R_foot"],
]

## [model part, zone, guard bone]. Fitted into the zone shell's box.
const TRUNK_PARTS := [
	["torso1up", &"upper_torso", "Spine2"],
	["torso1low", &"lower_torso", "Spine"],
]

## [model part, kind]. Fitted together, by the skull, into the head shell.
const HEAD_PARTS := [
	["skull", "bone"],
	["brain", "organ"],
]

## Fraction of the shell's inner size a fitted part may fill.
const SHELL_FILL := 0.86
const HEAD_FILL := 0.84

## part name -> {mesh: Mesh, xf: Transform3D (mesh to model space), points: PackedVector3Array (model space)}
static var _source: Dictionary = {}
## node name -> Vector3 origin in model space
static var _joints: Dictionary = {}
static var _loaded := false
static var _wet_materials: Dictionary = {}


## Returns one entry per fitted part:
## {name: String, kind: "muscle"|"bone"|"organ", zone: StringName, bone_idx: int,
##  mesh: Mesh, material: Material (may be null), local_xf: Transform3D}.
## `local_xf` maps mesh space into the bone's own space, so the part's world
## transform is `skeleton.global_transform * get_bone_global_pose(bone_idx) * local_xf`.
## Empty when the model or the guard's bones are missing.
static func fit(skeleton: Skeleton3D, zone_samples: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if skeleton == null or not _load_source():
		return out
	var g_frame: Variant = _guard_frame(skeleton)
	var m_frame: Variant = _model_frame()
	if g_frame == null or m_frame == null:
		return out
	var gf: Basis = g_frame
	var mf: Basis = m_frame

	var cross_scale: Dictionary = {}
	for spec in LIMB_PARTS:
		var entry := _fit_limb(skeleton, spec, gf, mf, zone_samples, cross_scale)
		if not entry.is_empty():
			out.append(entry)

	for spec in TRUNK_PARTS:
		var part := String(spec[0])
		var zone: StringName = spec[1]
		var b_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, spec[2])
		if b_idx < 0 or not _source.has(part):
			continue
		var bind: Variant = _box_fit(_source[part]["points"], _zone_points(zone_samples, zone), gf, mf, SHELL_FILL, false)
		if bind == null:
			continue
		out.append(_entry(skeleton, part, "organ", zone, b_idx, bind))

	var head_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, "Head")
	if head_idx >= 0 and _source.has("skull"):
		var head_bind: Variant = _box_fit(_source["skull"]["points"], _zone_points(zone_samples, &"head"), gf, mf, HEAD_FILL, true)
		if head_bind != null:
			for spec in HEAD_PARTS:
				if _source.has(String(spec[0])):
					out.append(_entry(skeleton, String(spec[0]), String(spec[1]), &"head", head_idx, head_bind))
	return out


static func _entry(skeleton: Skeleton3D, part: String, kind: String, zone: StringName, b_idx: int, bind: Transform3D) -> Dictionary:
	var src: Dictionary = _source[part]
	var mesh: Mesh = src["mesh"]
	var rest := skeleton.get_bone_global_rest(b_idx)
	var material: Material = null
	if mesh.get_surface_count() > 0:
		material = _wet_material(mesh.surface_get_material(0))
	return {
		"name": "Model_" + part,
		"kind": kind,
		"zone": zone,
		"bone_idx": b_idx,
		"mesh": mesh,
		"material": material,
		"local_xf": rest.affine_inverse() * bind * (src["xf"] as Transform3D),
	}


## A limb part follows the guard's bone segment: lengthwise it spans joint to
## joint, across it is scaled so the muscle fills the sleeve without reaching it.
static func _fit_limb(
	skeleton: Skeleton3D, spec: Array, gf: Basis, mf: Basis, zone_samples: Dictionary, cross_scale: Dictionary
) -> Dictionary:
	var part := String(spec[0])
	var kind := String(spec[1])
	var zone: StringName = spec[2]
	var b_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, spec[3])
	var d_idx := VisceralMeshPartitioner.find_bone_clean(skeleton, spec[4])
	if b_idx < 0 or d_idx < 0 or not _source.has(part):
		return {}
	if not _joints.has(String(spec[5])) or not _joints.has(String(spec[6])):
		return {}
	var gp := skeleton.get_bone_global_rest(b_idx).origin
	var gd := skeleton.get_bone_global_rest(d_idx).origin
	var mp: Vector3 = _joints[String(spec[5])]
	var md: Vector3 = _joints[String(spec[6])]
	var m_len := (md - mp).length()
	if m_len < 0.0001 or (gd - gp).length() < 0.0001:
		return {}
	var axial := (gd - gp).length() / m_len

	var across := axial
	if cross_scale.has(zone):
		across = float(cross_scale[zone])
	elif kind == "muscle":
		var model_r := _radius_around(_source[part]["points"], mp, md, 0.15, 0.85, 0.90)
		var shell_r := _radius_around(_zone_points(zone_samples, zone), gp, gd, 0.20, 0.80, 0.20)
		if model_r > 0.0 and shell_r > 0.0:
			across = clampf(shell_r * 0.90 / model_r, axial * 0.35, axial * 2.5)
		cross_scale[zone] = across

	var g_seg := _segment_frame(gd - gp, gf.z, gf.y)
	var m_seg := _segment_frame(md - mp, mf.z, mf.y)
	var basis := g_seg * Basis.from_scale(Vector3(across, axial, across)) * m_seg.transposed()
	var bind := Transform3D(basis, gp - basis * mp)
	return _entry(skeleton, part, kind, zone, b_idx, bind)


## Maps the model part's box into the zone shell's inner box (percentile bounds,
## shrunk by `fill`). `uniform` keeps the part's proportions and pins its top
## under the shell's top, for the skull.
static func _box_fit(
	part_points: PackedVector3Array, shell_points: PackedVector3Array, gf: Basis, mf: Basis, fill: float, uniform: bool
) -> Variant:
	if part_points.size() < 4 or shell_points.size() < 16:
		return null
	var m_lo := Vector3(INF, INF, INF)
	var m_hi := Vector3(-INF, -INF, -INF)
	var mf_t := mf.transposed()
	for p in part_points:
		var q := mf_t * p
		m_lo = m_lo.min(q)
		m_hi = m_hi.max(q)
	var gf_t := gf.transposed()
	var xs := PackedFloat32Array()
	var ys := PackedFloat32Array()
	var zs := PackedFloat32Array()
	for p in shell_points:
		var q := gf_t * p
		xs.append(q.x)
		ys.append(q.y)
		zs.append(q.z)
	xs.sort()
	ys.sort()
	zs.sort()
	var g_lo := Vector3(_pct(xs, 0.06), _pct(ys, 0.04), _pct(zs, 0.06))
	var g_hi := Vector3(_pct(xs, 0.94), _pct(ys, 0.96), _pct(zs, 0.94))
	var m_size := (m_hi - m_lo).max(Vector3(0.0001, 0.0001, 0.0001))
	var g_size := (g_hi - g_lo) * fill
	var s := g_size / m_size
	if uniform:
		var u := minf(s.x, minf(s.y, s.z))
		s = Vector3(u, u, u)
	else:
		# Keep the part's own proportions within reason: a shell box that runs
		# wide over the shoulders must not flatten the ribcage.
		var med := s.x + s.y + s.z - minf(s.x, minf(s.y, s.z)) - maxf(s.x, maxf(s.y, s.z))
		s = s.clamp(Vector3.ONE * med * 0.8, Vector3.ONE * med * 1.25)
	var m_centre := (m_lo + m_hi) * 0.5
	var g_centre := (g_lo + g_hi) * 0.5
	if uniform:
		# Top of the part sits just under the top of the shell; a head shell
		# often runs down the neck, so its centre is too low for the skull.
		g_centre.y = g_hi.y - (g_hi.y - g_lo.y) * (1.0 - fill) * 0.5 - (m_hi.y - m_centre.y) * s.y
	var basis := gf * Basis.from_scale(s) * mf_t
	return Transform3D(basis, gf * g_centre - basis * (mf * m_centre))


## Distance from the segment line that `pct` of the points inside [t0, t1] of
## the segment stay within. 0 when no point qualifies.
static func _radius_around(points: PackedVector3Array, a: Vector3, b: Vector3, t0: float, t1: float, pct: float) -> float:
	var seg := b - a
	var len2 := seg.length_squared()
	if len2 < 0.00000001:
		return 0.0
	var dists := PackedFloat32Array()
	for p in points:
		var t := (p - a).dot(seg) / len2
		if t < t0 or t > t1:
			continue
		dists.append((p - (a + seg * t)).length())
	if dists.size() < 6:
		return 0.0
	dists.sort()
	return _pct(dists, pct)


static func _pct(sorted: PackedFloat32Array, q: float) -> float:
	return sorted[clampi(int(round(q * float(sorted.size() - 1))), 0, sorted.size() - 1)]


## Columns: across, along `axis`, forward. Forward is `fwd_ref` made square to
## the axis, or `up_ref` when the axis runs nearly along `fwd_ref`.
static func _segment_frame(axis: Vector3, fwd_ref: Vector3, up_ref: Vector3) -> Basis:
	var y := axis.normalized()
	var ref := fwd_ref if absf(y.dot(fwd_ref.normalized())) < 0.9 else up_ref
	var z := (ref - y * ref.dot(y)).normalized()
	var x := y.cross(z).normalized()
	return Basis(x, y, z)


## Columns: body left, up, forward in the guard's bind space.
static func _guard_frame(skeleton: Skeleton3D) -> Variant:
	var l := VisceralMeshPartitioner.find_bone_clean(skeleton, "LeftArm")
	var r := VisceralMeshPartitioner.find_bone_clean(skeleton, "RightArm")
	var head := VisceralMeshPartitioner.find_bone_clean(skeleton, "Head")
	var hips := VisceralMeshPartitioner.find_bone_clean(skeleton, "Hips")
	if l < 0 or r < 0 or head < 0 or hips < 0:
		return null
	var left := skeleton.get_bone_global_rest(l).origin - skeleton.get_bone_global_rest(r).origin
	var up := skeleton.get_bone_global_rest(head).origin - skeleton.get_bone_global_rest(hips).origin
	return _body_frame(left, up)


static func _model_frame() -> Variant:
	for key in ["Leftarm", "Rightarm", "skull", "L_leg", "Rleg"]:
		if not _joints.has(key):
			return null
	var left: Vector3 = _joints["Leftarm"] - _joints["Rightarm"]
	var hip_mid: Vector3 = (_joints["L_leg"] + _joints["Rleg"]) * 0.5
	var up: Vector3 = _joints["skull"] - hip_mid
	return _body_frame(left, up)


static func _body_frame(left: Vector3, up: Vector3) -> Variant:
	if left.length_squared() < 0.00000001 or up.length_squared() < 0.00000001:
		return null
	var y := up.normalized()
	var x := (left - y * left.dot(y)).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


static func _zone_points(zone_samples: Dictionary, zone: StringName) -> PackedVector3Array:
	var samples: Dictionary = zone_samples.get(zone, {})
	return samples.get("positions", PackedVector3Array())


static func _load_source() -> bool:
	if _loaded:
		return not _source.is_empty()
	_loaded = true
	if not ResourceLoader.exists(MODEL_PATH):
		return false
	var scene := load(MODEL_PATH) as PackedScene
	if scene == null:
		return false
	var root := scene.instantiate()
	var top: Node = root.find_child(MODEL_ROOT, true, false)
	if top == null:
		top = root
	for node in top.find_children("*", "Node3D", true, false):
		var n3 := node as Node3D
		var xf := _xf_under(n3, top)
		if n3 is MeshInstance3D:
			var mi := n3 as MeshInstance3D
			if mi.mesh == null or mi.get_parent() == null:
				continue
			_source[String(mi.get_parent().name)] = {
				"mesh": mi.mesh,
				"xf": xf,
				"points": _mesh_points(mi.mesh, xf),
			}
		else:
			_joints[String(n3.name)] = xf.origin
	root.free()
	return not _source.is_empty()


static func _xf_under(node: Node3D, top: Node) -> Transform3D:
	var xf := node.transform
	var cursor := node.get_parent()
	while cursor != null and cursor != top:
		if cursor is Node3D:
			xf = (cursor as Node3D).transform * xf
		cursor = cursor.get_parent()
	return xf


static func _mesh_points(mesh: Mesh, xf: Transform3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for v in verts:
			out.append(xf * v)
	return out


## The model's own textured material made wet, two-sided for the open ends of
## its low-poly shells. Shared between parts and guards.
static func _wet_material(src: Material) -> Material:
	if src == null:
		return null
	if _wet_materials.has(src):
		return _wet_materials[src]
	var out := src
	if src is BaseMaterial3D:
		var m := (src as BaseMaterial3D).duplicate() as BaseMaterial3D
		m.roughness = minf(m.roughness, 0.38)
		m.metallic_specular = 0.62
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		out = m
	_wet_materials[src] = out
	return out

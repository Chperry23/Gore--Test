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
## The model's colour atlas, also used to texture loose flesh debris.
const MODEL_ALBEDO := "res://skeleton_gore_model_0.png"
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
## Bind-space metres every skinned vertex keeps inside the zone shell's surface:
## just under the inner flesh lining, so no part shows through the clothes.
const SHELL_MARGIN := 0.026
## Bind-space metres per cell of the shell vertex grid used for weight transfer.
const GRID_CELL := 0.035
## Shell vertices blended into each part vertex's skin weights.
const WEIGHT_NEIGHBOURS := 4

## Shells a part takes its skin weights from, by the part's zone.
const SHELL_ZONES := {
	&"upper_torso": [&"upper_torso", &"lower_torso"],
	&"lower_torso": [&"lower_torso", &"upper_torso"],
}

## part name -> {mesh: Mesh, xf: Transform3D (mesh to model space), points: PackedVector3Array (model space)}
static var _source: Dictionary = {}
## node name -> Vector3 origin in model space
static var _joints: Dictionary = {}
static var _loaded := false
static var _wet_materials: Dictionary = {}
## Skinned part meshes, shared by every guard built from the same shell.
static var _skinned_cache: Dictionary = {}
static var _flesh_chunk_mat: StandardMaterial3D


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


## Rebuilds each fitted part as a mesh skinned like the guard's own shell, so it
## bends with the body exactly as the clothes over it do instead of riding one
## bone rigidly, and pulls any vertex that lies outside the shell back inside
## it. Sets `skinned_mesh` (an ArrayMesh in bind space, drawn with the shell's
## Skin, its bind-space positions also in CUSTOM0) on each entry; an entry whose shell is missing keeps only `local_xf`.
## `zone_raw` is the partition's zone_raw: zone -> [{v, n, bi, bw, bpv}].
static func skin_to_shell(parts: Array[Dictionary], skeleton: Skeleton3D, zone_raw: Dictionary) -> void:
	var shell_count := 0
	for z in zone_raw:
		for surf in zone_raw[z]:
			shell_count += (surf["v"] as PackedVector3Array).size()
	var cache_key := "%d:%d" % [skeleton.get_bone_count(), shell_count]
	var cached: Dictionary = _skinned_cache.get(cache_key, {})
	var grids: Dictionary = {}
	for part in parts:
		var name := String(part["name"])
		if cached.has(name):
			part["skinned_mesh"] = cached[name]
			continue
		var zones: Array = SHELL_ZONES.get(part["zone"], [part["zone"]])
		var grid_key := ",".join(PackedStringArray(zones))
		if not grids.has(grid_key):
			grids[grid_key] = _shell_grid(zone_raw, zones)
		var grid: Dictionary = grids[grid_key]
		if (grid["pos"] as PackedVector3Array).is_empty():
			continue
		var rest := skeleton.get_bone_global_rest(int(part["bone_idx"]))
		var mesh := _skinned_mesh(part["mesh"], rest * (part["local_xf"] as Transform3D), grid, part["material"])
		if mesh != null:
			part["skinned_mesh"] = mesh
			cached[name] = mesh
	_skinned_cache[cache_key] = cached


static func _shell_grid(zone_raw: Dictionary, zones: Array) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var cells: Dictionary = {}
	for z in zones:
		for surf in zone_raw.get(z, []):
			var v: PackedVector3Array = surf["v"]
			var n: PackedVector3Array = surf["n"]
			var bi: PackedInt32Array = surf["bi"]
			var bw: PackedFloat32Array = surf["bw"]
			var bpv := int(surf["bpv"])
			for i in v.size():
				var idx := pos.size()
				pos.append(v[i])
				nrm.append(n[i].normalized() if i < n.size() else Vector3.ZERO)
				for k in 8:
					var has := k < bpv and i * bpv + k < bi.size()
					bones.append(bi[i * bpv + k] if has else 0)
					weights.append(bw[i * bpv + k] if has else 0.0)
				var c := _cell(v[i])
				if not cells.has(c):
					cells[c] = PackedInt32Array()
				var list: PackedInt32Array = cells[c]
				list.append(idx)
				cells[c] = list
	return {"pos": pos, "nrm": nrm, "bones": bones, "weights": weights, "cells": cells}


static func _cell(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x / GRID_CELL), floori(p.y / GRID_CELL), floori(p.z / GRID_CELL))


## Indices of up to `count` shell vertices nearest `p`, nearest first.
static func _nearest(grid: Dictionary, p: Vector3, count: int) -> PackedInt32Array:
	var pos: PackedVector3Array = grid["pos"]
	var cells: Dictionary = grid["cells"]
	var centre := _cell(p)
	var found := PackedInt32Array()
	var dists := PackedFloat32Array()
	for ring in range(1, 7):
		found.clear()
		dists.clear()
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				for z in range(-ring, ring + 1):
					var c := centre + Vector3i(x, y, z)
					if not cells.has(c):
						continue
					for idx in (cells[c] as PackedInt32Array):
						var d := pos[idx].distance_squared_to(p)
						var at := dists.bsearch(d)
						if at >= count:
							continue
						dists.insert(at, d)
						found.insert(at, idx)
						if dists.size() > count:
							dists.resize(count)
							found.resize(count)
		# A hit inside the searched cube is only certain once the cube reaches
		# past it; one more ring settles that.
		if found.size() >= count or (not found.is_empty() and ring >= 2):
			return found
	return found


static func _skinned_mesh(src: Mesh, to_bind: Transform3D, grid: Dictionary, material: Material) -> ArrayMesh:
	var g_nrm: PackedVector3Array = grid["nrm"]
	var g_pos: PackedVector3Array = grid["pos"]
	var g_bones: PackedInt32Array = grid["bones"]
	var g_weights: PackedFloat32Array = grid["weights"]
	var nrm_basis := to_bind.basis.inverse().transposed()
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var arrays := src.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var new_v := PackedVector3Array()
		var new_n := PackedVector3Array()
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		new_v.resize(verts.size())
		new_n.resize(norms.size())
		bones.resize(verts.size() * 4)
		weights.resize(verts.size() * 4)
		for i in verts.size():
			var p := to_bind * verts[i]
			var near := _nearest(grid, p, WEIGHT_NEIGHBOURS)
			if near.is_empty():
				return null
			# Keep the vertex inside the shell: the nearest shell vertex's face
			# normal points out of the body.
			var s0 := g_pos[near[0]]
			var sn := g_nrm[near[0]]
			if sn.length_squared() > 0.5:
				var out_d := (p - s0).dot(sn) + SHELL_MARGIN
				if out_d > 0.0:
					p -= sn * out_d
			new_v[i] = p
			if i < norms.size():
				new_n[i] = (nrm_basis * norms[i]).normalized()
			# Blend the neighbours' weights by inverse distance, keep the four largest.
			var acc: Dictionary = {}
			for idx in near:
				var inv := 1.0 / (sqrt(g_pos[idx].distance_squared_to(p)) + 0.004)
				for k in 8:
					var w := g_weights[idx * 8 + k]
					if w <= 0.0:
						continue
					var b := g_bones[idx * 8 + k]
					acc[b] = float(acc.get(b, 0.0)) + w * inv
			var ranked: Array = acc.keys()
			ranked.sort_custom(func(a, b): return float(acc[a]) > float(acc[b]))
			var total := 0.0
			for k in mini(4, ranked.size()):
				total += float(acc[ranked[k]])
			for k in 4:
				var has := k < ranked.size() and total > 0.0
				bones[i * 4 + k] = int(ranked[k]) if has else 0
				weights[i * 4 + k] = float(acc[ranked[k]]) / total if has else 0.0
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = new_v
		if not new_n.is_empty():
			arr[Mesh.ARRAY_NORMAL] = new_n
		arr[Mesh.ARRAY_TEX_UV] = arrays[Mesh.ARRAY_TEX_UV]
		if arrays[Mesh.ARRAY_TANGENT] != null and not new_n.is_empty():
			# The model's normal map needs its tangents carried into bind space.
			var tans: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
			var new_t := PackedFloat32Array()
			new_t.resize(tans.size())
			for i in tans.size() / 4:
				var t := (to_bind.basis * Vector3(tans[i * 4], tans[i * 4 + 1], tans[i * 4 + 2])).normalized()
				new_t[i * 4] = t.x
				new_t[i * 4 + 1] = t.y
				new_t[i * 4 + 2] = t.z
				new_t[i * 4 + 3] = tans[i * 4 + 3]
			arr[Mesh.ARRAY_TANGENT] = new_t
		arr[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = weights
		# Bind-space position in CUSTOM0, as on the shell, so wounds can reach the anatomy.
		var c0 := PackedFloat32Array()
		c0.resize(new_v.size() * 4)
		for i in new_v.size():
			c0[i * 4] = new_v[i].x
			c0[i * 4 + 1] = new_v[i].y
			c0[i * 4 + 2] = new_v[i].z
			c0[i * 4 + 3] = 1.0
		arr[Mesh.ARRAY_CUSTOM0] = c0
		var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
		out.surface_set_material(out.get_surface_count() - 1, material)
	return out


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
		# The clamp only ever shrinks an axis: growing one past its own fit is
		# what pushed the ribcage out through the shirt.
		var med := s.x + s.y + s.z - minf(s.x, minf(s.y, s.z)) - maxf(s.x, maxf(s.y, s.z))
		s = s.min(Vector3.ONE * med * 1.25)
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


## Wet torn flesh for loose debris, textured from the anatomy model's atlas so
## chunks match the muscle seen inside wounds. Triplanar in object space: each
## chunk shows a few centimetres of the atlas. Vertex or instance colour tints
## it (clot, raw muscle, fat). Shared, built once.
static func flesh_chunk_material() -> StandardMaterial3D:
	if _flesh_chunk_mat != null:
		return _flesh_chunk_mat
	var m := StandardMaterial3D.new()
	if ResourceLoader.exists(MODEL_ALBEDO):
		m.albedo_texture = load(MODEL_ALBEDO) as Texture2D
		m.uv1_triplanar = true
		m.uv1_scale = Vector3(2.2, 2.2, 2.2)
	m.albedo_color = Color(0.62, 0.20, 0.17)
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.34
	m.metallic_specular = 0.6
	m.clearcoat_enabled = true
	m.clearcoat = 0.25
	m.clearcoat_roughness = 0.3
	_flesh_chunk_mat = m
	return m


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

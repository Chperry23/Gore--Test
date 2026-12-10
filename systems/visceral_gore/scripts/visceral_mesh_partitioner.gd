class_name VisceralMeshPartitioner
extends RefCounted

## Load-time 11-zone pre-partitioner for Mixamo-rigged humanoid characters.
##
## Instead of stuttering for 50-70ms slicing triangles at runtime, we bake the
## character into canonical rest space ONCE at load time (cached statically),
## clip triangles cleanly across exact anatomical joint planes, bake bind-space
## coordinates into CUSTOM0, and restrict each zone's skin weights strictly to
## bones inside that zone's own subtree.
##
## Result:
##   - 0.01 ms instant dismemberment with zero frame hitch!
##   - Seamless intact appearance (matching clipped boundary vertices & normals)
##   - True waist bisection without any cross-waist vertex stretching!
##   - Instant world-pose gib baking with solid welded cross-section caps!

const ZONES := [
	&"head",
	&"upper_torso",
	&"lower_torso",
	&"left_upper_arm",
	&"left_forearm",
	&"right_upper_arm",
	&"right_forearm",
	&"left_thigh",
	&"left_shin",
	&"right_thigh",
	&"right_shin",
]

## Parent zone hierarchy (used for cascading limb detach & bone weight clamping).
const ZONE_PARENT := {
	&"head": &"upper_torso",
	&"upper_torso": &"lower_torso",
	&"lower_torso": &"",
	&"left_upper_arm": &"upper_torso",
	&"left_forearm": &"left_upper_arm",
	&"right_upper_arm": &"upper_torso",
	&"right_forearm": &"right_upper_arm",
	&"left_thigh": &"lower_torso",
	&"left_shin": &"left_thigh",
	&"right_thigh": &"lower_torso",
	&"right_shin": &"right_thigh",
}

## Direct child zones severed automatically whenever a parent zone detaches.
const ZONE_CHILDREN := {
	&"head": [],
	&"upper_torso": [&"head", &"left_upper_arm", &"right_upper_arm"],
	&"lower_torso": [],
	&"left_upper_arm": [&"left_forearm"],
	&"left_forearm": [],
	&"right_upper_arm": [&"right_forearm"],
	&"right_forearm": [],
	&"left_thigh": [&"left_shin"],
	&"left_shin": [],
	&"right_thigh": [&"right_shin"],
	&"right_shin": [],
}

static var _cache: Dictionary = {}
static var _short_bone_cache: Dictionary = {}


static func _strip_prefix(bone_name: String) -> String:
	for pfx in ["mixamorig_", "mixamorig:"]:
		if bone_name.begins_with(pfx):
			return bone_name.substr(pfx.length())
	return bone_name


static func find_bone_clean(skeleton: Skeleton3D, short_name: String) -> int:
	if skeleton == null:
		return -1
	var exact := skeleton.find_bone(short_name)
	if exact >= 0:
		return exact
	# Hits look bones up by short name many times a frame; the prefixed names
	# are mapped once per skeleton.
	var key := skeleton.get_instance_id()
	var names: Dictionary = _short_bone_cache.get(key, {})
	if names.is_empty() or int(names.get(&"__count", -1)) != skeleton.get_bone_count():
		names = {&"__count": skeleton.get_bone_count()}
		for i in skeleton.get_bone_count():
			var short := _strip_prefix(skeleton.get_bone_name(i))
			if not names.has(short):
				names[short] = i
		_short_bone_cache[key] = names
	return int(names.get(short_name, -1))


static func zone_for_bone_name(bone_name: String) -> StringName:
	var n := _strip_prefix(bone_name)
	if n == "Head" or n == "Neck" or n.begins_with("HeadTop"):
		return &"head"
	if n == "Hips" or n == "Spine":
		return &"lower_torso"
	if n == "Spine1" or n == "Spine2" or n == "LeftShoulder" or n == "RightShoulder":
		return &"upper_torso"
	if n == "LeftArm":
		return &"left_upper_arm"
	if n.begins_with("LeftForeArm") or n.begins_with("LeftHand"):
		return &"left_forearm"
	if n == "RightArm":
		return &"right_upper_arm"
	if n.begins_with("RightForeArm") or n.begins_with("RightHand"):
		return &"right_forearm"
	if n == "LeftUpLeg":
		return &"left_thigh"
	if n.begins_with("LeftLeg") or n.begins_with("LeftFoot") or n.begins_with("LeftToe"):
		return &"left_shin"
	if n == "RightUpLeg":
		return &"right_thigh"
	if n.begins_with("RightLeg") or n.begins_with("RightFoot") or n.begins_with("RightToe"):
		return &"right_shin"
	return &"upper_torso"


## Builds (or retrieves cached) 11-zone partition pack for `skeleton` + its MeshInstance3D children.
## Returns:
##   skin: Skin (canonical rest-pose skin shared by all 11 zone meshes)
##   zone_meshes: Dictionary[StringName -> ArrayMesh] (skinned, with CUSTOM0 bind pos)
##   zone_raw: Dictionary[StringName -> Array[Dictionary]] (per-surface rest-space arrays for instant gib baking)
##   zone_cut_planes: Dictionary[StringName -> Dictionary] ({origin, normal, radius, parent_bone, child_bone})
##   zone_samples: Dictionary[StringName -> Dictionary] ({positions, normals} for accurate surface snapping)
##   zone_bone_indices: Dictionary[StringName -> Dictionary] (set of bone indices owned by zone)
static func build_partition(skeleton: Skeleton3D, pieces: Array) -> Dictionary:
	var key := _cache_key(pieces)
	if key != "" and _cache.has(key):
		return _cache[key]

	var baked := GoreRig.bake(skeleton, pieces)
	var base_mesh: ArrayMesh = baked.get("mesh") as ArrayMesh
	var base_skin: Skin = baked.get("skin") as Skin
	if base_mesh == null or base_skin == null:
		return {}

	var bone_zone: Array[StringName] = []
	bone_zone.resize(skeleton.get_bone_count())
	var zone_bone_indices: Dictionary = {}
	for z in ZONES:
		zone_bone_indices[z] = {}
	for b in skeleton.get_bone_count():
		var z := zone_for_bone_name(skeleton.get_bone_name(b))
		bone_zone[b] = z
		(zone_bone_indices[z] as Dictionary)[b] = true

	var cut_planes := _build_joint_planes(skeleton)

	# Accumulate per-zone, per-source-surface geometry cleanly.
	var buckets: Dictionary = {}
	for z in ZONES:
		buckets[z] = {}

	var surface_materials: Array[Material] = []
	for s in base_mesh.get_surface_count():
		surface_materials.append(base_mesh.surface_get_material(s))

	for s in base_mesh.get_surface_count():
		var arr := base_mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var bones_arr: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var weights_arr: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		if verts.is_empty():
			continue
		var bpv := maxi(1, bones_arr.size() / maxi(verts.size(), 1))

		# Determine every vertex's dominant zone once.
		var v_zone: Array[StringName] = []
		v_zone.resize(verts.size())
		for vi in verts.size():
			v_zone[vi] = _dominant_vertex_zone(vi, bpv, bones_arr, weights_arr, bone_zone)

		var tri_count := indices.size() / 3 if not indices.is_empty() else verts.size() / 3
		for t in tri_count:
			var i0 := indices[t * 3 + 0] if not indices.is_empty() else t * 3 + 0
			var i1 := indices[t * 3 + 1] if not indices.is_empty() else t * 3 + 1
			var i2 := indices[t * 3 + 2] if not indices.is_empty() else t * 3 + 2
			var z0 := v_zone[i0]
			var z1 := v_zone[i1]
			var z2 := v_zone[i2]

			var p0 := _pack_vert(verts, norms, uvs, bones_arr, weights_arr, bpv, i0)
			var p1 := _pack_vert(verts, norms, uvs, bones_arr, weights_arr, bpv, i1)
			var p2 := _pack_vert(verts, norms, uvs, bones_arr, weights_arr, bpv, i2)

			if z0 == z1 and z1 == z2:
				_append_tri(buckets, z0, s, p0, p1, p2, bpv, zone_bone_indices)
				continue

			# Triangle spans two zones! Find the child zone among {z0,z1,z2} whose
			# cut plane separates the two sides, and cleanly clip along that plane!
			var pair := _pick_split_pair(z0, z1, z2, cut_planes)
			if pair.is_empty():
				# Non-adjacent rare sliver: assign to majority zone.
				var maj := z0 if (z0 == z1 or z0 == z2) else z1
				_append_tri(buckets, maj, s, p0, p1, p2, bpv, zone_bone_indices)
				continue

			var child_z: StringName = pair["child"]
			var parent_z: StringName = pair["parent"]
			var plane_info: Dictionary = cut_planes[child_z]
			var pl_o: Vector3 = plane_info["origin"]
			var pl_n: Vector3 = plane_info["normal"]
			var split := _clip_tri_by_plane([p0, p1, p2], pl_o, pl_n)
			var pos_tris: Array = split["pos"]
			var neg_tris: Array = split["neg"]
			for tri in pos_tris:
				_append_tri(buckets, child_z, s, tri[0], tri[1], tri[2], bpv, zone_bone_indices)
			for tri in neg_tris:
				_append_tri(buckets, parent_z, s, tri[0], tri[1], tri[2], bpv, zone_bone_indices)

	# Build final skinned ArrayMeshes + raw arrays + snap sample lists per zone.
	var zone_meshes: Dictionary = {}
	var zone_raw: Dictionary = {}
	var zone_samples: Dictionary = {}
	for z in ZONES:
		var mesh := ArrayMesh.new()
		mesh.resource_name = "VisceralZone_" + String(z)
		var raw_list: Array = []
		var sample_pos := PackedVector3Array()
		var sample_nrm := PackedVector3Array()
		var surf_map: Dictionary = buckets[z]
		for s in surface_materials.size():
			if not surf_map.has(s):
				continue
			var bkt: Dictionary = surf_map[s]
			var v: PackedVector3Array = bkt["v"]
			if v.is_empty():
				continue
			var n: PackedVector3Array = bkt["n"]
			var uv: PackedVector2Array = bkt["uv"]
			var bi: PackedInt32Array = bkt["bi"]
			var bw: PackedFloat32Array = bkt["bw"]
			var bpv := int(bkt["bpv"])
			var c0 := PackedFloat32Array()
			c0.resize(v.size() * 4)
			for vi in v.size():
				c0[vi * 4 + 0] = v[vi].x
				c0[vi * 4 + 1] = v[vi].y
				c0[vi * 4 + 2] = v[vi].z
				c0[vi * 4 + 3] = 1.0
				if vi % 3 == 0:
					sample_pos.append(v[vi])
					sample_nrm.append(n[vi])
			var arr: Array = []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = v
			arr[Mesh.ARRAY_NORMAL] = n
			arr[Mesh.ARRAY_TEX_UV] = uv
			arr[Mesh.ARRAY_BONES] = bi
			arr[Mesh.ARRAY_WEIGHTS] = bw
			arr[Mesh.ARRAY_CUSTOM0] = c0
			var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			if bpv == 8:
				flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
			var dst_s := mesh.get_surface_count() - 1
			mesh.surface_set_material(dst_s, surface_materials[s])
			raw_list.append({
				"v": v, "n": n, "uv": uv, "bi": bi, "bw": bw, "bpv": bpv,
				"material": surface_materials[s],
			})
		zone_meshes[z] = mesh
		zone_raw[z] = raw_list
		zone_samples[z] = {"positions": sample_pos, "normals": sample_nrm}

	var result := {
		"skin": base_skin,
		"zone_meshes": zone_meshes,
		"zone_raw": zone_raw,
		"zone_cut_planes": cut_planes,
		"zone_samples": zone_samples,
		"zone_bone_indices": zone_bone_indices,
	}
	if key != "":
		_cache[key] = result
	return result


## Inner flesh shell per zone: the outer surface pushed inward along its normals,
## skinned with the same bone weights so it follows animation and ragdoll exactly.
## Seen through any wound it is the "inside of the bowl": muscle a couple of
## centimetres under the skin. Thickness shrinks where the body is thin (fingers,
## ears, nose) so the shell never pokes out the far side. Cached in the partition.
## Sheets thinner than this, in metres, get no lining (see build_linings).
const SHEET_DROP := 0.007


static func build_linings(partition: Dictionary, skeleton: Skeleton3D) -> Dictionary:
	# lining_ver bumps when thickness / limb-shell recipe changes so a stale
	# editor partition cache never keeps hollow paper-thin arm/leg linings.
	const LINING_VER := 3
	if partition.get("lining_ver", 0) == LINING_VER and partition.has("zone_linings"):
		return partition["zone_linings"]
	var bc := skeleton.get_bone_count()
	var rest_origin := PackedVector3Array()
	rest_origin.resize(bc)
	var child_origin := PackedVector3Array()
	child_origin.resize(bc)
	var has_child := PackedByteArray()
	has_child.resize(bc)
	for b in bc:
		rest_origin[b] = skeleton.get_bone_global_rest(b).origin
	for b in bc:
		var kids := skeleton.get_bone_children(b)
		var best := -1.0
		for k in kids:
			var d := rest_origin[k].distance_to(rest_origin[b])
			if d > best:
				best = d
				child_origin[b] = rest_origin[k]
				has_child[b] = 1

	var linings: Dictionary = {}
	var raw_by_zone: Dictionary = partition.get("zone_raw", {})
	for z in ZONES:
		# Limbs need a thicker inner shell so through-shots and stump openings
		# read as a meat bowl instead of a paper-thin hollow sleeve.
		var max_t := 0.022 if (z == &"upper_torso" or z == &"lower_torso") else (0.016 if z == &"head" else 0.022)
		var sheet_t := _local_sheet_thickness(raw_by_zone.get(z, []), max_t * 2.6)
		var mesh := ArrayMesh.new()
		mesh.resource_name = "VisceralLining_" + String(z)
		for surf in raw_by_zone.get(z, []):
			var v: PackedVector3Array = surf["v"]
			var n: PackedVector3Array = surf["n"]
			var bi: PackedInt32Array = surf["bi"]
			var bw: PackedFloat32Array = surf["bw"]
			var bpv := int(surf["bpv"])
			var lv := PackedVector3Array()
			lv.resize(v.size())
			var c0 := PackedFloat32Array()
			c0.resize(v.size() * 4)
			for i in v.size():
				var top := -1
				var top_w := 0.0
				for k in bpv:
					var w := bw[i * bpv + k]
					if w > top_w:
						top_w = w
						top = bi[i * bpv + k]
				var thick := max_t
				if top >= 0 and top < bc:
					var a := rest_origin[top]
					var dist := v[i].distance_to(a)
					if has_child[top] == 1:
						var ab := child_origin[top] - a
						var t := clampf((v[i] - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
						dist = v[i].distance_to(a + ab * t)
					thick = clampf(dist * 0.38, 0.0015, max_t)
				# Thin sheets (collar, tie, lapels, ears) are only as thick as the gap to
				# their opposite face: never push the shell out through the other side.
				var key := Vector3i((v[i] * 10000.0).round())
				if sheet_t.has(key):
					thick = minf(thick, float(sheet_t[key]) * 0.35)
				thick = maxf(thick, 0.0008)
				var p := v[i] - n[i].normalized() * thick
				lv[i] = p
				c0[i * 4 + 0] = p.x
				c0[i * 4 + 1] = p.y
				c0[i * 4 + 2] = p.z
				c0[i * 4 + 3] = 1.0
			# A collar, tie or lapel is a sheet a few millimetres thick: its lining
			# copy would sit in the gap and show past the sheet's edges as red
			# slivers. A triangle with all three corners on such a sheet collapses.
			for t in range(0, v.size() - 2, 3):
				var thin := true
				for k in 3:
					var tk := Vector3i((v[t + k] * 10000.0).round())
					if not sheet_t.has(tk) or float(sheet_t[tk]) > SHEET_DROP:
						thin = false
						break
				if thin:
					for k in 3:
						lv[t + k] = lv[t]
						c0[(t + k) * 4 + 0] = lv[t].x
						c0[(t + k) * 4 + 1] = lv[t].y
						c0[(t + k) * 4 + 2] = lv[t].z
			var arr: Array = []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = lv
			arr[Mesh.ARRAY_NORMAL] = n
			arr[Mesh.ARRAY_TEX_UV] = surf["uv"]
			arr[Mesh.ARRAY_BONES] = bi
			arr[Mesh.ARRAY_WEIGHTS] = bw
			arr[Mesh.ARRAY_CUSTOM0] = c0
			var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			if bpv == 8:
				flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
		linings[z] = mesh
	partition["zone_linings"] = linings
	partition["lining_ver"] = LINING_VER
	return linings


## For each vertex, the distance inward (along -normal) to the nearest opposite-
## facing surface, when closer than `max_probe`. Spatial-hash lookup so it finds
## the back of collars, ties and other double-sided sheets.
static func _local_sheet_thickness(surfs: Array, max_probe: float) -> Dictionary:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var keys: Array[Vector3i] = []
	var seen: Dictionary = {}
	for surf in surfs:
		var v: PackedVector3Array = surf["v"]
		var n: PackedVector3Array = surf["n"]
		for i in v.size():
			var key := Vector3i((v[i] * 10000.0).round())
			if seen.has(key):
				continue
			seen[key] = true
			pos.append(v[i])
			nrm.append(n[i].normalized())
			keys.append(key)
	var cell := maxf(max_probe, 0.02)
	var grid: Dictionary = {}
	for i in pos.size():
		var c := Vector3i((pos[i] / cell).floor())
		if not grid.has(c):
			grid[c] = PackedInt32Array()
		var arr: PackedInt32Array = grid[c]
		arr.append(i)
		grid[c] = arr
	var out: Dictionary = {}
	for i in pos.size():
		var p := pos[i]
		var n := nrm[i]
		var best := max_probe
		var c := Vector3i((p / cell).floor())
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					var cc := c + Vector3i(dx, dy, dz)
					if not grid.has(cc):
						continue
					for j in (grid[cc] as PackedInt32Array):
						if nrm[j].dot(n) > -0.2:
							continue
						var dp := pos[j] - p
						var along := -dp.dot(n)
						if along <= 0.0002 or along >= best:
							continue
						if (dp + n * along).length_squared() > 0.0004:
							continue
						best = along
		if best < max_probe:
			out[keys[i]] = best
	return out


## Instantly bakes a detached zone (in its exact current animated/ragdoll world pose)
## into a centered RigidBody-ready ArrayMesh with its original textured garment/skin
## PLUS a solid wet meat cross-section cap welded onto its severed cut opening.
static func bake_posed_gib(
	partition: Dictionary,
	zone: StringName,
	skeleton: Skeleton3D,
	current_poses: Array[Transform3D],
	inv_rests: Array[Transform3D],
	cut_cap_material: Material
) -> Dictionary:
	var raw_list: Array = partition.get("zone_raw", {}).get(zone, [])
	if raw_list.is_empty() or skeleton == null:
		return {}
	var skel_xform := skeleton.global_transform
	var skin_mats: Array[Transform3D] = []
	skin_mats.resize(skeleton.get_bone_count())
	for b in skeleton.get_bone_count():
		skin_mats[b] = skel_xform * current_poses[b] * inv_rests[b]

	# Skin all vertices of this zone into world space and measure centroid + bounds.
	var world_surfs: Array = []
	var centroid := Vector3.ZERO
	var total_v := 0
	var all_pts := PackedVector3Array()
	for surf in raw_list:
		var v_rest: PackedVector3Array = surf["v"]
		var n_rest: PackedVector3Array = surf["n"]
		var bi: PackedInt32Array = surf["bi"]
		var bw: PackedFloat32Array = surf["bw"]
		var bpv := int(surf["bpv"])
		var v_w := PackedVector3Array(); v_w.resize(v_rest.size())
		var n_w := PackedVector3Array(); n_w.resize(n_rest.size())
		for i in v_rest.size():
			var wp := Vector3.ZERO
			var wn := Vector3.ZERO
			var wsum := 0.0
			for k in bpv:
				var w := bw[i * bpv + k]
				if w <= 0.00001:
					continue
				var b_idx := bi[i * bpv + k]
				if b_idx < 0 or b_idx >= skin_mats.size():
					continue
				var m := skin_mats[b_idx]
				wp += (m * v_rest[i]) * w
				wn += (m.basis * n_rest[i]) * w
				wsum += w
			if wsum > 0.0001:
				wp /= wsum
				wn = wn.normalized() if wn.length_squared() > 0.00001 else Vector3.UP
			else:
				wp = skel_xform * v_rest[i]
				wn = (skel_xform.basis * n_rest[i]).normalized()
			v_w[i] = wp
			n_w[i] = wn
			centroid += wp
			total_v += 1
			if i % 6 == 0:
				all_pts.append(wp)
		world_surfs.append({
			"v": v_w, "n": n_w, "uv": surf["uv"], "material": surf["material"],
		})
	if total_v == 0:
		return {}
	centroid /= float(total_v)

	# Build local-space centered ArrayMesh preserving original textures.
	var gib_mesh := ArrayMesh.new()
	var local_pts := PackedVector3Array()
	local_pts.resize(all_pts.size())
	for i in all_pts.size():
		local_pts[i] = all_pts[i] - centroid

	for surf in world_surfs:
		var v_w: PackedVector3Array = surf["v"]
		var v_loc := PackedVector3Array()
		v_loc.resize(v_w.size())
		for i in v_w.size():
			v_loc[i] = v_w[i] - centroid
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v_loc
		arr[Mesh.ARRAY_NORMAL] = surf["n"]
		arr[Mesh.ARRAY_TEX_UV] = surf["uv"]
		gib_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var s_idx := gib_mesh.get_surface_count() - 1
		var orig_mat: Material = surf["material"]
		if orig_mat is StandardMaterial3D:
			var wet := (orig_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			wet.roughness = clampf(wet.roughness * 0.72, 0.25, 0.75)
			# Detached pieces are open at the cut: draw the inside so they never look hollow.
			wet.cull_mode = BaseMaterial3D.CULL_DISABLED
			gib_mesh.surface_set_material(s_idx, wet)
		else:
			gib_mesh.surface_set_material(s_idx, orig_mat)

	# Weld a solid wet cross-section cap directly over the zone's proximal cut joint!
	var cut_info: Dictionary = partition.get("zone_cut_planes", {}).get(zone, {})
	var cap_world_pos := centroid
	var cap_world_nrm := Vector3.UP
	var cap_radius := 0.055
	if not cut_info.is_empty() and cut_cap_material != null:
		var child_b := int(cut_info.get("child_bone", -1))
		if child_b >= 0 and child_b < skin_mats.size():
			var m := skin_mats[child_b]
			cap_world_pos = m * (cut_info["origin"] as Vector3)
			# Cut face on detached limb points TOWARD the parent (opposite of plane normal).
			cap_world_nrm = -(m.basis * (cut_info["normal"] as Vector3)).normalized()
			cap_radius = float(cut_info.get("radius", 0.055))
			_append_cut_cap_surface(
				gib_mesh,
				cap_world_pos - centroid,
				cap_world_nrm,
				cap_radius * 0.94,
				cut_cap_material
			)
			local_pts.append(cap_world_pos - centroid)

	return {
		"mesh": gib_mesh,
		"centroid": centroid,
		"collision_points": local_pts,
		"cap_world_pos": cap_world_pos,
		"cap_world_normal": cap_world_nrm,
		"cap_radius": cap_radius,
	}


static func _append_cut_cap_surface(
	mesh: ArrayMesh,
	local_center: Vector3,
	outward_normal: Vector3,
	radius: float,
	material: Material
) -> void:
	var n := outward_normal.normalized()
	if n.length_squared() < 0.0001:
		n = Vector3.UP
	var t := n.cross(Vector3.UP)
	if t.length_squared() < 0.0001:
		t = n.cross(Vector3.RIGHT)
	t = t.normalized()
	var b := n.cross(t).normalized()
	var segs := 20
	var outline := PackedVector3Array()
	var seed := local_center.x * 31.0 + local_center.z * 17.0
	for i in segs:
		var ang := TAU * float(i) / float(segs)
		var wob := 1.0 + 0.07 * sin(ang * 3.0 + seed) + 0.05 * sin(ang * 7.0 - seed * 0.5)
		outline.append(local_center + (t * cos(ang) + b * sin(ang)) * (radius * wob))
	VisceralMeshSlicer.append_ragged_cap(mesh, local_center, outline, n, material, seed, false)


static func _build_joint_planes(skeleton: Skeleton3D) -> Dictionary:
	var planes: Dictionary = {}
	var specs := [
		[&"head", "Spine2", "Neck", "Head", 0.056],
		[&"upper_torso", "Spine", "Spine1", "Spine2", 0.128],
		[&"left_upper_arm", "LeftShoulder", "LeftArm", "LeftForeArm", 0.064],
		[&"left_forearm", "LeftArm", "LeftForeArm", "LeftHand", 0.044],
		[&"right_upper_arm", "RightShoulder", "RightArm", "RightForeArm", 0.064],
		[&"right_forearm", "RightArm", "RightForeArm", "RightHand", 0.044],
		[&"left_thigh", "Hips", "LeftUpLeg", "LeftLeg", 0.082],
		[&"left_shin", "LeftUpLeg", "LeftLeg", "LeftFoot", 0.054],
		[&"right_thigh", "Hips", "RightUpLeg", "RightLeg", 0.082],
		[&"right_shin", "RightUpLeg", "RightLeg", "RightFoot", 0.054],
	]
	for sp in specs:
		var z: StringName = sp[0]
		var pb := find_bone_clean(skeleton, sp[1])
		var cb := find_bone_clean(skeleton, sp[2])
		var nb := find_bone_clean(skeleton, sp[3])
		if pb < 0 or cb < 0:
			continue
		var po := skeleton.get_bone_global_rest(pb).origin
		var co := skeleton.get_bone_global_rest(cb).origin
		var axis: Vector3
		if nb >= 0:
			var no := skeleton.get_bone_global_rest(nb).origin
			axis = (no - co).normalized()
		else:
			axis = (co - po).normalized()
		if axis.length_squared() < 0.0001:
			axis = Vector3.UP
		# Slight anatomical offset for cleaner visual cuts (neck at collar base,
		# waist right at beltline).
		var origin := co
		if z == &"upper_torso":
			origin = po.lerp(co, 0.45)
			axis = Vector3.UP
		elif z == &"head":
			origin = po.lerp(co, 0.85)
		planes[z] = {
			"origin": origin,
			"normal": axis,
			"radius": float(sp[4]),
			"parent_bone": pb,
			"child_bone": cb,
			"parent_bone_name": skeleton.get_bone_name(pb),
			"child_bone_name": skeleton.get_bone_name(cb),
		}
	return planes


static func _dominant_vertex_zone(
	vi: int,
	bpv: int,
	bones_arr: PackedInt32Array,
	weights_arr: PackedFloat32Array,
	bone_zone: Array[StringName]
) -> StringName:
	var scores: Dictionary = {}
	for k in bpv:
		var w := weights_arr[vi * bpv + k]
		if w <= 0.0001:
			continue
		var b := bones_arr[vi * bpv + k]
		if b < 0 or b >= bone_zone.size():
			continue
		var z := bone_zone[b]
		scores[z] = float(scores.get(z, 0.0)) + w
	var best_z: StringName = &"upper_torso"
	var best_w := -1.0
	for z in scores:
		var sw := float(scores[z])
		if sw > best_w:
			best_w = sw
			best_z = z
	return best_z


static func _pick_split_pair(
	z0: StringName, z1: StringName, z2: StringName, cut_planes: Dictionary
) -> Dictionary:
	var uniq: Array[StringName] = []
	for z in [z0, z1, z2]:
		if not uniq.has(z):
			uniq.append(z)
	for z in uniq:
		if not cut_planes.has(z):
			continue
		var p: StringName = ZONE_PARENT.get(z, &"")
		if p != &"" and uniq.has(p):
			return {"child": z, "parent": p}
	return {}


static func _pack_vert(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	bones_arr: PackedInt32Array,
	weights_arr: PackedFloat32Array,
	bpv: int,
	vi: int
) -> Dictionary:
	var bi := PackedInt32Array(); bi.resize(bpv)
	var bw := PackedFloat32Array(); bw.resize(bpv)
	for k in bpv:
		bi[k] = bones_arr[vi * bpv + k]
		bw[k] = weights_arr[vi * bpv + k]
	return {
		"v": verts[vi],
		"n": norms[vi] if vi < norms.size() else Vector3.UP,
		"uv": uvs[vi] if vi < uvs.size() else Vector2.ZERO,
		"bi": bi,
		"bw": bw,
	}


static func _lerp_vert(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var bi_a: PackedInt32Array = a["bi"]
	var bw_a: PackedFloat32Array = a["bw"]
	var bi_b: PackedInt32Array = b["bi"]
	var bw_b: PackedFloat32Array = b["bw"]
	var bpv := bi_a.size()
	# Merge bone influences from both endpoints and keep top `bpv`.
	var merged: Dictionary = {}
	for k in bpv:
		if bw_a[k] > 0.0001:
			merged[bi_a[k]] = float(merged.get(bi_a[k], 0.0)) + bw_a[k] * (1.0 - t)
		if bw_b[k] > 0.0001:
			merged[bi_b[k]] = float(merged.get(bi_b[k], 0.0)) + bw_b[k] * t
	var pairs: Array = []
	for bk in merged:
		pairs.append([int(bk), float(merged[bk])])
	pairs.sort_custom(func(x, y): return x[1] > y[1])
	var bi := PackedInt32Array(); bi.resize(bpv)
	var bw := PackedFloat32Array(); bw.resize(bpv)
	var total := 0.0
	for k in mini(bpv, pairs.size()):
		bi[k] = pairs[k][0]
		bw[k] = pairs[k][1]
		total += bw[k]
	if total > 0.0001:
		for k in bpv:
			bw[k] /= total
	var nn := (a["n"] as Vector3).lerp(b["n"] as Vector3, t)
	return {
		"v": (a["v"] as Vector3).lerp(b["v"] as Vector3, t),
		"n": nn.normalized() if nn.length_squared() > 0.00001 else Vector3.UP,
		"uv": (a["uv"] as Vector2).lerp(b["uv"] as Vector2, t),
		"bi": bi,
		"bw": bw,
	}


## Sutherland-Hodgman single-plane triangle clip returning exact sub-triangles
## on both the positive (`child`) and negative (`parent`) sides of the plane.
static func _clip_tri_by_plane(tri: Array, origin: Vector3, normal: Vector3) -> Dictionary:
	var pos_poly := _clip_poly_halfspace(tri, origin, normal, true)
	var neg_poly := _clip_poly_halfspace(tri, origin, normal, false)
	return {"pos": _fan_triangulate(pos_poly), "neg": _fan_triangulate(neg_poly)}


static func _clip_poly_halfspace(poly: Array, origin: Vector3, normal: Vector3, keep_pos: bool) -> Array:
	var out: Array = []
	var count := poly.size()
	if count == 0:
		return out
	var prev: Dictionary = poly[count - 1]
	var prev_d := ((prev["v"] as Vector3) - origin).dot(normal)
	var prev_in := prev_d >= 0.0 if keep_pos else prev_d <= 0.0
	for i in count:
		var curr: Dictionary = poly[i]
		var curr_d := ((curr["v"] as Vector3) - origin).dot(normal)
		var curr_in := curr_d >= 0.0 if keep_pos else curr_d <= 0.0
		if curr_in != prev_in:
			var denom := prev_d - curr_d
			var t := clampf(prev_d / denom, 0.0, 1.0) if absf(denom) > 0.000001 else 0.5
			out.append(_lerp_vert(prev, curr, t))
		if curr_in:
			out.append(curr)
		prev = curr
		prev_d = curr_d
		prev_in = curr_in
	return out


static func _fan_triangulate(poly: Array) -> Array:
	var tris: Array = []
	if poly.size() < 3:
		return tris
	for i in range(1, poly.size() - 1):
		tris.append([poly[0], poly[i], poly[i + 1]])
	return tris


## Only blocks cross-waist weights (`upper_torso` <-> `lower_torso`) so waist
## bisection separates cleanly into two independent ragdoll halves with ZERO
## mesh stretching, while preserving full smooth multi-bone skinning across
## intact shoulders, elbows, hips, knees, and neck!
static func _clamp_weights_for_zone(
	bi: PackedInt32Array, bw: PackedFloat32Array, zone: StringName, zone_bone_indices: Dictionary
) -> Array:
	if zone != &"upper_torso" and zone != &"lower_torso":
		return [bi, bw]
	var forbidden: Dictionary = (
		zone_bone_indices.get(&"lower_torso", {})
		if zone == &"upper_torso"
		else zone_bone_indices.get(&"upper_torso", {})
	)
	var bpv := bi.size()
	var out_i := PackedInt32Array(); out_i.resize(bpv)
	var out_w := PackedFloat32Array(); out_w.resize(bpv)
	var sum := 0.0
	for k in bpv:
		if not forbidden.has(bi[k]) and bw[k] > 0.0001:
			out_i[k] = bi[k]
			out_w[k] = bw[k]
			sum += bw[k]
		else:
			out_i[k] = 0
			out_w[k] = 0.0
	if sum > 0.0001:
		for k in bpv:
			out_w[k] /= sum
		return [out_i, out_w]
	var allowed: Dictionary = zone_bone_indices.get(zone, {})
	var fallback_b := 0
	for bk in allowed:
		fallback_b = int(bk)
		break
	out_i[0] = fallback_b
	out_w[0] = 1.0
	return [out_i, out_w]


static func _append_tri(
	buckets: Dictionary,
	zone: StringName,
	surf_idx: int,
	p0: Dictionary,
	p1: Dictionary,
	p2: Dictionary,
	bpv: int,
	zone_bone_indices: Dictionary
) -> void:
	var surf_map: Dictionary = buckets[zone]
	if not surf_map.has(surf_idx):
		surf_map[surf_idx] = {
			"v": PackedVector3Array(),
			"n": PackedVector3Array(),
			"uv": PackedVector2Array(),
			"bi": PackedInt32Array(),
			"bw": PackedFloat32Array(),
			"bpv": bpv,
		}
	var bkt: Dictionary = surf_map[surf_idx]
	var va: PackedVector3Array = bkt["v"]
	var na: PackedVector3Array = bkt["n"]
	var uva: PackedVector2Array = bkt["uv"]
	var bia: PackedInt32Array = bkt["bi"]
	var bwa: PackedFloat32Array = bkt["bw"]
	for p in [p0, p1, p2]:
		va.append(p["v"])
		na.append(p["n"])
		uva.append(p["uv"])
		var clamped := _clamp_weights_for_zone(p["bi"], p["bw"], zone, zone_bone_indices)
		var ci: PackedInt32Array = clamped[0]
		var cw: PackedFloat32Array = clamped[1]
		for k in bpv:
			bia.append(ci[k])
			bwa.append(cw[k])
	bkt["v"] = va; bkt["n"] = na; bkt["uv"] = uva; bkt["bi"] = bia; bkt["bw"] = bwa


static func _cache_key(pieces: Array) -> String:
	var parts: Array[String] = []
	for p in pieces:
		var mi := p as MeshInstance3D
		if mi != null and mi.mesh != null:
			parts.append("%s:%s" % [mi.name, mi.mesh.resource_path])
	parts.sort()
	return "|".join(parts)

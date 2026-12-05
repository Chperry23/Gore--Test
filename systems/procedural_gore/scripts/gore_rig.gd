class_name GoreRig
extends RefCounted

## The one place that knows how an imported model is laid out, so every other
## gore collaborator can keep its single-mesh contract.
##
## Godot's importer keeps one `Skin` per `MeshInstance3D` for exporters that
## write separate mesh nodes (the Maya/Mixamo layout), and a bind pose maps that
## piece's own vertex space onto a bone. Reading the body piece's bind for every
## piece therefore displaces the head and the gear, which is what put the skull
## outside the body. `bake` removes that class of bug instead of teaching the
## hitbox, lining, cut and gib code about pieces: it welds the pieces once at
## load time into
##
##   one ArrayMesh whose vertices are the rig's rest pose, and
##   one Skin from `Skeleton3D.create_skin_from_rest_transforms()`.
##
## Skinning is a weighted sum of affine transforms, so re-expressing a vertex in
## rest space and rebinding it to the canonical skin renders the same surface at
## rest and under any pose. The result is cached per (model, dropped pieces)
## because the standing target and the seated clone bake the same rig.

const MAX_INFLUENCES := 8

## Baked results survive across instances of one model: the guard and its clone
## load the same FBX meshes and only the skeleton instance differs.
static var _cache: Dictionary = {}


## Returns `{mesh, skin, target, surface_piece, report}` for the skinned pieces
## under `skeleton`. `target` is the piece the baked mesh belongs on (its node
## carries the rig's own transform); every other piece is hidden by the caller.
## `drop_piece_names` are the pieces a caller does not want in the bake (the
## player's head). No skinned piece is left un-baked when the skeleton is null.
static func bake(
	skeleton: Skeleton3D,
	pieces: Array,
	drop_piece_names: PackedStringArray = PackedStringArray()
) -> Dictionary:
	var skinned: Array[MeshInstance3D] = []
	var target: MeshInstance3D = null
	for entry in pieces:
		var piece := entry as MeshInstance3D
		if piece == null or piece.mesh == null or piece.skin == null:
			continue
		skinned.append(piece)
		if target == null:
			target = piece
	var report := {
		"pieces": skinned.size(),
		"surfaces": 0,
		"dropped_pieces": 0,
		"fallback_vertices": 0,
		"non_identity_pieces": 0,
		"identical_binds": true,
	}
	if skeleton == null or skinned.is_empty() or target == null:
		return _empty_result(report)

	var cached := _read_cache(skinned, drop_piece_names)
	if not cached.is_empty():
		report["identical_binds"] = bool(cached["report"].get("identical_binds", true))
		cached["target"] = target
		return cached

	var canvas := skeleton.create_skin_from_rest_transforms()
	if canvas == null:
		return _empty_result(report)

	var built := ArrayMesh.new()
	built.resource_name = String(target.mesh.resource_name)
	var surface_piece := PackedStringArray()
	var fallback_vertices := 0
	var dropped_pieces := 0
	for piece in skinned:
		if _is_dropped(piece, drop_piece_names):
			dropped_pieces += 1
			continue
		if not _is_skeleton_local(piece):
			report["non_identity_pieces"] = int(report["non_identity_pieces"]) + 1
		var piece_skin := piece.skin
		var binds := _bind_map(piece_skin, skeleton)
		if binds.is_empty():
			continue
		var mesh := piece.mesh
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			var rebuilt := _bake_surface(arrays, binds, piece_skin, skeleton)
			var baked_arrays: Variant = rebuilt.get("arrays")
			if not baked_arrays is Array:
				continue
			built.add_surface_from_arrays(
				mesh.surface_get_primitive_type(surface),
				baked_arrays as Array,
				[],
				{},
				Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if int(rebuilt["bones_per_vertex"]) == 8 else 0
			)
			built.surface_set_material(built.get_surface_count() - 1, mesh.surface_get_material(surface))
			surface_piece.append(String(piece.name))
			fallback_vertices += int(rebuilt["fallback_vertices"])
	report["surfaces"] = built.get_surface_count()
	report["dropped_pieces"] = dropped_pieces
	report["fallback_vertices"] = fallback_vertices
	report["identical_binds"] = _binds_match(skinned, skeleton)
	if built.get_surface_count() == 0:
		return _empty_result(report)
	var result := {
		"mesh": built,
		"skin": canvas,
		"target": target,
		"surface_piece": surface_piece,
		"report": report,
	}
	_write_cache(skinned, drop_piece_names, result)
	return result


static func _empty_result(report: Dictionary) -> Dictionary:
	return {
		"mesh": null,
		"skin": null,
		"target": null,
		"surface_piece": PackedStringArray(),
		"report": report,
	}


## Model path plus the dropped pieces identify a bake. Instances without a
## resource path (a runtime-built mesh) bake per call instead of sharing.
static func _cache_key(pieces: Array[MeshInstance3D], drop_names: PackedStringArray) -> String:
	if pieces.is_empty():
		return ""
	var path := String(pieces[0].mesh.resource_path)
	if path.is_empty():
		return ""
	var drops := PackedStringArray(drop_names)
	drops.sort()
	return path + "|" + ",".join(drops)


static func _read_cache(pieces: Array[MeshInstance3D], drop_names: PackedStringArray) -> Dictionary:
	var key := _cache_key(pieces, drop_names)
	if key.is_empty() or not _cache.has(key):
		return {}
	return _cache[key] as Dictionary


static func _write_cache(
	pieces: Array[MeshInstance3D],
	drop_names: PackedStringArray,
	result: Dictionary
) -> void:
	var key := _cache_key(pieces, drop_names)
	if key.is_empty():
		return
	_cache[key] = result


## A piece is dropped by node name, ignoring case, because an FBX node can be
## `Head` on one export and `head` on another.
static func _is_dropped(piece: MeshInstance3D, drop_names: PackedStringArray) -> bool:
	if drop_names.is_empty():
		return false
	var node_name := String(piece.name).to_lower()
	for entry in drop_names:
		var wanted := String(entry).to_lower()
		if not wanted.is_empty() and node_name == wanted:
			return true
	return false


## Named binds hold the bone name; indexed binds hold the index already. The
## skeleton may still carry the Mixamo spelling, so both sides go through the one
## name rule before they are compared.
static func _bind_map(skin: Skin, skeleton: Skeleton3D) -> Dictionary:
	var binds := {}
	for bind in skin.get_bind_count():
		var bone_idx := skin.get_bind_bone(bind)
		if bone_idx < 0:
			var bind_name := skin.get_bind_name(bind)
			if bind_name == &"":
				continue
			var raw := String(bind_name)
			bone_idx = skeleton.find_bone(
				StringName(GorePoseSync.normalize_bone_name(raw))
			)
			if bone_idx < 0:
				bone_idx = skeleton.find_bone(StringName(raw))
		if bone_idx >= 0 and bone_idx < skeleton.get_bone_count():
			binds[bind] = bone_idx
	return binds


## A piece whose node transform is the skeleton's contributes vertices in the
## skeleton's own space. A piece parented elsewhere (or scaled) cannot be welded
## exactly, so the report names it and the bake still uses its rest pose.
static func _is_skeleton_local(piece: MeshInstance3D) -> bool:
	var local := piece.transform
	var position_close := local.origin.length() < 0.0001
	var scale_close := absf(local.basis.determinant() - 1.0) < 0.0001
	return position_close and scale_close


## One surface of one piece, re-expressed in the rig's rest space and rebound to
## the canonical skin. Bones are rewritten to bone indices (the canonical skin's
## bind index), so `GoreCutCapBuilder.retarget_weights` and the splitter keep
## working with one bind mapping.
static func _bake_surface(
	arrays: Array,
	binds: Dictionary,
	piece_skin: Skin,
	skeleton: Skeleton3D
) -> Dictionary:
	var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
	if not vertex_value is PackedVector3Array:
		return {}
	var vertices := vertex_value as PackedVector3Array
	var vertex_count := vertices.size()
	if vertex_count == 0:
		return {}
	var source_bones: PackedInt32Array = (
		arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] is PackedInt32Array
		else PackedInt32Array()
	)
	var source_weights: PackedFloat32Array = (
		arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array
		else PackedFloat32Array()
	)
	var source_normals: PackedVector3Array = (
		arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array
		else PackedVector3Array()
	)
	var source_tangents: PackedFloat32Array = (
		arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] is PackedFloat32Array
		else PackedFloat32Array()
	)
	var bones_per_vertex := 4
	if not source_bones.is_empty():
		bones_per_vertex = clampi(source_bones.size() / vertex_count, 1, MAX_INFLUENCES)
	# Per-bind rest transform: the piece's own bind maps its vertex space onto
	# the bone, and the bone's global rest maps that onto the rig's rest space.
	var rest_by_bind := {}
	for bind in piece_skin.get_bind_count():
		if not binds.has(bind):
			continue
		var bone_idx := int(binds[bind])
		rest_by_bind[bind] = skeleton.get_bone_global_rest(bone_idx) * piece_skin.get_bind_pose(bind)
	var fallback_bone := -1
	if not binds.is_empty():
		fallback_bone = int(binds.values()[0])
	if fallback_bone < 0:
		fallback_bone = 0

	var out: Array = arrays.duplicate()
	var out_vertices := PackedVector3Array()
	var out_normals := PackedVector3Array()
	var out_tangents := PackedFloat32Array()
	var out_bones := PackedInt32Array()
	var out_weights := PackedFloat32Array()
	out_vertices.resize(vertex_count)
	out_normals.resize(vertex_count)
	out_bones.resize(vertex_count * bones_per_vertex)
	out_weights.resize(vertex_count * bones_per_vertex)
	if not source_tangents.is_empty():
		out_tangents.resize(vertex_count * 4)
	var fallback_vertices := 0
	for vi in vertex_count:
		var point := Vector3.ZERO
		var normal_out := Vector3.ZERO
		var tangent_out := Vector3.ZERO
		var total := 0.0
		var written_bones: Array[int] = []
		var written_weights: Array[float] = []
		for slot in bones_per_vertex:
			var source := vi * bones_per_vertex + slot
			if source >= source_bones.size() or source >= source_weights.size():
				break
			var weight := source_weights[source]
			if weight <= 0.0:
				continue
			var bind := source_bones[source]
			if not rest_by_bind.has(bind):
				continue
			var xform: Transform3D = rest_by_bind[bind]
			var bone_idx := int(binds[bind])
			point += (xform * vertices[vi]) * weight
			if vi < source_normals.size():
				normal_out += (xform.basis * source_normals[vi]) * weight
			if not source_tangents.is_empty():
				tangent_out += (
					xform.basis
					* Vector3(
						source_tangents[vi * 4],
						source_tangents[vi * 4 + 1],
						source_tangents[vi * 4 + 2]
					)
				) * weight
			total += weight
			var merged := false
			for k in written_bones.size():
				if written_bones[k] == bone_idx:
					written_weights[k] += weight
					merged = true
					break
			if merged:
				continue
			if written_bones.size() >= bones_per_vertex:
				break
			written_bones.append(bone_idx)
			written_weights.append(weight)
		if written_bones.is_empty() or total <= 0.0001:
			# A vertex with no usable influence keeps its imported position: the
			# mesh is already in rest space, so mapping it through the fallback
			# bone would move it twice. It is pinned to that bone for posing and
			# counted, so a malformed skin is reported rather than hidden.
			written_bones = [fallback_bone]
			written_weights = [1.0]
			point = vertices[vi]
			normal_out = source_normals[vi] if vi < source_normals.size() else Vector3.ZERO
			tangent_out = Vector3(
				source_tangents[vi * 4] if not source_tangents.is_empty() else 0.0,
				source_tangents[vi * 4 + 1] if not source_tangents.is_empty() else 0.0,
				source_tangents[vi * 4 + 2] if not source_tangents.is_empty() else 0.0
			)
			total = 1.0
			fallback_vertices += 1
		out_vertices[vi] = point
		if normal_out.length_squared() > 0.000001:
			normal_out = normal_out.normalized()
		out_normals[vi] = normal_out if normal_out.length_squared() > 0.000001 else Vector3.UP
		for slot in bones_per_vertex:
			if slot < written_bones.size():
				out_bones[vi * bones_per_vertex + slot] = written_bones[slot]
				out_weights[vi * bones_per_vertex + slot] = written_weights[slot] / total
			else:
				out_bones[vi * bones_per_vertex + slot] = 0
				out_weights[vi * bones_per_vertex + slot] = 0.0
		if not out_tangents.is_empty():
			var length := tangent_out.length()
			if length > 0.000001:
				tangent_out = tangent_out / length
			out_tangents[vi * 4] = tangent_out.x
			out_tangents[vi * 4 + 1] = tangent_out.y
			out_tangents[vi * 4 + 2] = tangent_out.z
			out_tangents[vi * 4 + 3] = source_tangents[vi * 4 + 3] if vi * 4 + 3 < source_tangents.size() else 1.0
	out[Mesh.ARRAY_VERTEX] = out_vertices
	out[Mesh.ARRAY_NORMAL] = out_normals
	out[Mesh.ARRAY_BONES] = out_bones
	out[Mesh.ARRAY_WEIGHTS] = out_weights
	if out_tangents.is_empty():
		out.erase(Mesh.ARRAY_TANGENT)
	else:
		out[Mesh.ARRAY_TANGENT] = out_tangents
	return {
		"arrays": out,
		"bones_per_vertex": bones_per_vertex,
		"fallback_vertices": fallback_vertices,
	}


## Whether every piece binds the skeleton the same way. Pieces that agree share
## binds, which is the Blender export the gore system was written for; a report of
## `false` is the Maya layout that this bake resolves.
static func _binds_match(pieces: Array[MeshInstance3D], skeleton: Skeleton3D) -> bool:
	if pieces.size() < 2:
		return true
	var first := _bind_map(pieces[0].skin, skeleton)
	for index in range(1, pieces.size()):
		var other := _bind_map(pieces[index].skin, skeleton)
		if first.size() != other.size():
			return false
		for bind in first:
			if not other.has(bind) or int(other[bind]) != int(first[bind]):
				return false
	return true

class_name GoreCutCapBuilder
extends RefCounted

## Turns the classified cut-boundary edges into filled cap meshes. The source
## extraction supplies per-surface edge ownership, vertex data, retained-vertex
## sources and skin arrays; this class owns the fragile part: welding seam
## duplicates, chaining loops and open paths, projecting them, rejecting tiny
## loop projections from direct triangulation while retaining fallback
## coverage, triangulating, and supplying a deliberate irregular fallback disk
## when a loop cannot be closed. It emits the world-space gib cap and a
## rest-space skinned retained-body cap that reuses each rim vertex's bind
## indices and weights.
##
## AR3D Mesh Tools (MIT) and Godot-Destruction (MIT) are technique references
## for interior cut surfaces and convex debris. No addon code is copied.

const MIN_CAP_AREA := 0.00004
const MIN_SKINNED_CAP_AREA := 0.0000001


func build(
	cap_surfaces: Array[Dictionary],
	mesh_xform: Transform3D,
	pose_delta_provider: Callable,
	centroid: Vector3,
	min_point: Vector3,
	max_point: Vector3,
	cap_material: Material,
	body_center: Vector3 = Vector3.ZERO,
	body_cap_material: Material = null,
	cap_radius_limit: float = 0.0
) -> Dictionary:
	# The area thresholds are metres squared: `GoreRig` bakes every capped
	# surface into the rig's rest space before a cut reads it.
	var inner_cap_material: Material = body_cap_material if body_cap_material != null else cap_material
	var cap_vertices := PackedVector3Array()
	var cap_normals := PackedVector3Array()
	var cap_uvs := PackedVector2Array()
	var cap_indices := PackedInt32Array()
	var all_stump_loops: Array[Dictionary] = []
	var body_fallback_loops: Array[Dictionary] = []
	var body_cap_mesh := ArrayMesh.new()
	var pose_cache := {}

	for surface in cap_surfaces:
		# The cut's own plane edges are the only real cap boundary; other
		# boundary counts (a duplicated neck seam) are not the lid.
		var plane_edges = surface.get("plane_edges", {})
		var edges: Dictionary = surface["edges"]
		var vertices: PackedVector3Array = surface["vertices"]
		var dominant: PackedInt32Array = surface["dominant"]
		var boundary_edges: Array[Vector2i] = []
		if plane_edges is Dictionary and not plane_edges.is_empty():
			for edge_key in plane_edges:
				boundary_edges.append(edge_key)
		else:
			for edge_key in edges:
				var record: Array = edges[edge_key]
				if int(record[0]) > 0 and int(record[1]) > 0:
					boundary_edges.append(edge_key)
		if boundary_edges.is_empty():
			continue

		# UV seams split the same physical cut point into different vertex
		# indices. Weld boundary endpoints by position before chaining loops.
		var welded := _weld_boundary_edges(
			boundary_edges,
			vertices,
			dominant,
							surface.get("kept_sources", {}),
				surface.get("all_sources", {}),
				mesh_xform,
			pose_delta_provider,
			pose_cache,
			surface.get("world_override", {})
		)
		var boundary_points: Dictionary = welded["points"]
		var sources: Dictionary = welded["sources"]
		var welded_edges: Array[Vector2i] = welded["edges"]
		var chains := _chain_boundary_paths(welded_edges)
		var loops: Array = chains.get("loops", [])
		var paths: Array = chains.get("paths", [])
		for loop in loops:
			if loop.size() < 3:
				continue
			var points := PackedVector3Array()
			for boundary_id in loop:
				points.append(boundary_points[boundary_id])
			var center := Vector3.ZERO
			for point in points:
				center += point
			center /= float(points.size())
			var normal := _loop_normal(points, center)
			if normal.length_squared() < 0.000001:
				normal = _best_fit_normal(points, center)
			if normal.length_squared() < 0.000001:
				normal = Vector3.UP

			# The cap faces out of the gib at the cut. The limb centroid is a
			# stable reference even when a UV seam gives the loop no useful
			# orientation.
			if normal.dot(center - centroid) < 0.0:
				normal = -normal
			var tangent := _tangent_for(normal)
			var bitangent := normal.cross(tangent).normalized()
			var polygon := PackedVector2Array()
			var radius := 0.0001
			for point in points:
				var flat := Vector2((point - center).dot(tangent), (point - center).dot(bitangent))
				polygon.append(flat)
				radius = maxf(radius, flat.length())
			var can_cap := absf(_polygon_area(polygon)) >= MIN_CAP_AREA
			var triangles := PackedInt32Array()
			if can_cap:
				triangles = Geometry2D.triangulate_polygon(polygon)
				can_cap = not triangles.is_empty()
			# A garment rung (the shirt's collar around a neck cut) crosses the
			# same plane as the flesh opening at a wider radius. The gib lid is
			# the flesh hole: an oversized loop still gets its retained-body
			# cover below, but it must not grow a skirt around the severed piece.
			var cap_too_wide := cap_radius_limit > 0.0 and radius > cap_radius_limit
			if can_cap and not cap_too_wide:
				var base := cap_vertices.size()
				for point in points:
					var flat := Vector2(
						(point - center).dot(tangent), (point - center).dot(bitangent)
					)
					cap_vertices.append(point)
					cap_normals.append(normal)
					cap_uvs.append(Vector2(0.5, 0.5) + flat / maxf(radius * 2.0, 0.0001))
				for triangle_start in range(0, triangles.size() - 2, 3):
					_append_triangle(
						cap_indices,
						cap_vertices,
						base + triangles[triangle_start],
						base + triangles[triangle_start + 1],
						base + triangles[triangle_start + 2],
						normal
					)
			# The same boundary loop closes the retained body side. A skinned
			# surface is preferred; the world-space loop remains available when
			# the retained mesh cannot supply skin data.
			var body_loop := {
				"points": points.duplicate(),
				"normal": -normal,
				"center": center,
			}
			all_stump_loops.append(body_loop)
			var skinned_ok := _append_skinned_body_surface(
				loop,
				sources,
				surface,
				body_center,
				inner_cap_material,
				body_cap_mesh,
				false
			)
			if not skinned_ok:
				body_fallback_loops.append(body_loop)
			if not can_cap and not cap_too_wide:
				_append_fallback_disk(
					cap_vertices,
					cap_normals,
					cap_uvs,
					cap_indices,
					points,
					centroid,
					min_point,
					max_point,
					cap_radius_limit
				)

		# A surface can contain closed loops and any number of open branches.
		# Each path is handled separately, so one successful loop cannot
		# suppress a different branch's fallback coverage.
		for path in paths:
			var path_points := PackedVector3Array()
			for boundary_id in path:
				path_points.append(boundary_points[boundary_id])
			# A two-point chain is a degenerate chord left by a triangle whose
			# corner sits exactly on the plane. Capping it adds a tilted plate
			# beside the real ring, which reads as a pale blob next to it.
			if path.size() < 3:
				continue
			var path_center := Vector3.ZERO
			for point in path_points:
				path_center += point
			path_center /= float(path_points.size())
			var path_normal := _best_fit_normal(path_points, path_center)
			if path_normal.length_squared() < 0.000001:
				path_normal = Vector3.UP
			if path_normal.dot(path_center - centroid) < 0.0:
				path_normal = -path_normal
			_append_fallback_disk(
				cap_vertices,
				cap_normals,
				cap_uvs,
				cap_indices,
				path_points,
				centroid,
				min_point,
				max_point,
				cap_radius_limit
			)
			var body_loop := {
				"points": path_points.duplicate(),
				"normal": -path_normal,
				"center": path_center,
				"unordered": true,
			}
			all_stump_loops.append(body_loop)
			var skinned_ok := _append_skinned_body_surface(
				path,
				sources,
				surface,
				body_center,
				inner_cap_material,
				body_cap_mesh,
				true
			)
			if not skinned_ok:
				body_fallback_loops.append(body_loop)

	var body_cap: ArrayMesh = body_cap_mesh if body_cap_mesh.get_surface_count() > 0 else null
	if body_cap == null:
		# No skinned surface could be built: keep every usable loop for the
		# fitted fallback rather than silently dropping part of the cut.
		body_fallback_loops = all_stump_loops.duplicate()
	if cap_vertices.is_empty():
		return {
			"cap_mesh": null,
			"cap_points": PackedVector3Array(),
			"body_cap_mesh": body_cap,
			"body_fallback_loops": body_fallback_loops,
		}
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = cap_vertices
	arrays[Mesh.ARRAY_NORMAL] = cap_normals
	arrays[Mesh.ARRAY_TEX_UV] = cap_uvs
	arrays[Mesh.ARRAY_INDEX] = cap_indices
	var cap_mesh := ArrayMesh.new()
	cap_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	cap_mesh.surface_set_material(0, cap_material)
	return {
		"cap_mesh": cap_mesh,
		"cap_points": cap_vertices,
		"body_cap_mesh": body_cap,
		"body_fallback_loops": body_fallback_loops,
	}


## Builds one retained-body cap surface in rest space, copying each rim
## vertex's bind indices and weights from the source skinned mesh. Boundary
## vertices usually belong to the removed limb, so their weights are retargeted
## onto the retained bones exactly like the mixed triangles that stay behind; a
## rim that was entirely limb-weighted is pinned to the parent bone. The cap is
## a shallow recessed bowl rather than a flat disc: the rim sits on the cut, the
## inner ring is pulled back along the cut normal and the centre is deeper, so
## the body side reads as an open cavity of wet tissue instead of a rigid plug.
## Returns false only when skin data or a usable polygon is missing, so the
## caller can keep the fitted fallback for that branch.
func _append_skinned_body_surface(
	boundary_ids: PackedInt32Array,
	sources: Dictionary,
	surface: Dictionary,
	body_center: Vector3,
	material: Material,
	body_cap_mesh: ArrayMesh,
	unordered: bool
) -> bool:
	if material == null:
		return false
	var bones_per_vertex := int(surface.get("bones_per_vertex", 0))
	if bones_per_vertex != 4 and bones_per_vertex != 8:
		return false
	var bones: PackedInt32Array = surface.get("bones", PackedInt32Array())
	var weights: PackedFloat32Array = surface.get("weights", PackedFloat32Array())
	var rest_vertices: PackedVector3Array = surface.get("vertices", PackedVector3Array())
	if bones.is_empty() or weights.is_empty() or rest_vertices.is_empty():
		return false
	var bind_to_bone: Array = surface.get("bind_to_bone", [])
	var bone_set: Dictionary = surface.get("bone_set", {})
	var fallback_bind := int(surface.get("fallback_bind", -1))
	if bind_to_bone.is_empty() or fallback_bind < 0:
		return false

	var rest_points := PackedVector3Array()
	var source_ids := PackedInt32Array()
	for boundary_id in boundary_ids:
		if not sources.has(boundary_id):
			return false
		var source := int(sources[boundary_id])
		if source < 0 or source >= rest_vertices.size():
			return false
		rest_points.append(rest_vertices[source])
		source_ids.append(source)
	if rest_points.size() < 3:
		return false
	# A three- or four-point loop is a triangular/quadratic flap, not a rim: its
	# inset bowl is one flat facet and reads as a pale plate under the ceiling
	# key. Let the fitted 16-segment bowl cover that opening instead.
	if rest_points.size() < 5:
		return false

	var center := Vector3.ZERO
	for point in rest_points:
		center += point
	center /= float(rest_points.size())
	var normal := _best_fit_normal(rest_points, center)
	if normal.length_squared() < 0.000001:
		return false
	if normal.dot(center - body_center) < 0.0:
		normal = -normal
	# A real cut face is roughly perpendicular to the direction out of the body.
	# A skin seam presents an open path lying almost edge-on to that direction;
	# projecting it would make a vertical card above the shoulders. Reject it so
	# the caller can place one fitted bowl at the sever plane instead.
	var outward := center - body_center
	if outward.length_squared() > 0.000001:
		outward = outward.normalized()
		if absf(normal.dot(outward)) < 0.55:
			return false
	var tangent := _tangent_for(normal)
	var bitangent := normal.cross(tangent).normalized()

	if unordered:
		var order: Array[int] = []
		for i in rest_points.size():
			order.append(i)
		order.sort_custom(
			func(a: int, b: int) -> bool:
				var angle_a := atan2(
					(rest_points[a] - center).dot(bitangent),
					(rest_points[a] - center).dot(tangent)
				)
				var angle_b := atan2(
					(rest_points[b] - center).dot(bitangent),
					(rest_points[b] - center).dot(tangent)
				)
				return angle_a < angle_b
		)
		var ordered_points := PackedVector3Array()
		var ordered_sources := PackedInt32Array()
		for index in order:
			ordered_points.append(rest_points[index])
			ordered_sources.append(source_ids[index])
		rest_points = ordered_points
		source_ids = ordered_sources

	var polygon := PackedVector2Array()
	var radius := 0.0001
	for point in rest_points:
		var flat := Vector2((point - center).dot(tangent), (point - center).dot(bitangent))
		polygon.append(flat)
		radius = maxf(radius, flat.length())
	if absf(_polygon_area(polygon)) < MIN_SKINNED_CAP_AREA:
		return false
	# Keep the triangulation check: a self-intersecting or degenerate loop is
	# not a cut face, and the fitted fallback is the safer cover for it.
	if Geometry2D.triangulate_polygon(polygon).is_empty():
		return false

	var out_vertices := PackedVector3Array()
	var out_normals := PackedVector3Array()
	var out_uvs := PackedVector2Array()
	var out_bones := PackedInt32Array()
	var out_weights := PackedFloat32Array()

	var rim_start := out_vertices.size()
	for i in rest_points.size():
		var flat := Vector2(
			(rest_points[i] - center).dot(tangent),
			(rest_points[i] - center).dot(bitangent)
		)
		out_vertices.append(rest_points[i])
		out_normals.append(normal)
		out_uvs.append(Vector2(0.5, 0.5) + flat / maxf(radius * 2.0, 0.0001))
		var rim_skin := _retargeted_skin(
			source_ids[i],
			bones_per_vertex,
			bones,
			weights,
			bind_to_bone,
			bone_set,
			fallback_bind
		)
		if rim_skin.is_empty():
			return false
		_append_skin_slots(out_bones, out_weights, rim_skin, bones_per_vertex)

	# A shallow bowl, not a plug: the inner ring is scaled toward the cut centre
	# and pulled back along the cut normal, and the centre is deeper still. The
	# depth scales with the opening, so a neck cut is about a centimetre and a
	# hip cut a couple of centimetres, in the rig's rest units.
	var inset_scale := 0.52
	var bowl_depth := clampf(radius * 0.20, 0.0001, 0.40)
	var inset_start := out_vertices.size()
	for i in rest_points.size():
		var inset_point := (
			center + (rest_points[i] - center) * inset_scale - normal * bowl_depth
		)
		var flat := Vector2(
			(inset_point - center).dot(tangent),
			(inset_point - center).dot(bitangent)
		)
		out_vertices.append(inset_point)
		out_normals.append(normal)
		out_uvs.append(Vector2(0.5, 0.5) + flat / maxf(radius * 2.0, 0.0001))
		var inset_skin := _retargeted_skin(
			source_ids[i],
			bones_per_vertex,
			bones,
			weights,
			bind_to_bone,
			bone_set,
			fallback_bind
		)
		if inset_skin.is_empty():
			return false
		_append_skin_slots(out_bones, out_weights, inset_skin, bones_per_vertex)

	var center_index := out_vertices.size()
	out_vertices.append(center - normal * bowl_depth * 1.55)
	out_normals.append(normal)
	out_uvs.append(Vector2(0.5, 0.5))
	var closest := 0
	var closest_distance := INF
	for i in rest_points.size():
		var distance := rest_points[i].distance_squared_to(center)
		if distance < closest_distance:
			closest_distance = distance
			closest = i
	var center_skin := _retargeted_skin(
		source_ids[closest],
		bones_per_vertex,
		bones,
		weights,
		bind_to_bone,
		bone_set,
		fallback_bind
	)
	if center_skin.is_empty():
		return false
	_append_skin_slots(out_bones, out_weights, center_skin, bones_per_vertex)

	var out_indices := PackedInt32Array()
	var rim_count := rest_points.size()
	for i in rim_count:
		var next := (i + 1) % rim_count
		_append_triangle(
			out_indices, out_vertices, rim_start + i, rim_start + next, inset_start + next, normal
		)
		_append_triangle(
			out_indices, out_vertices, rim_start + i, inset_start + next, inset_start + i, normal
		)
	for i in rim_count:
		var next := (i + 1) % rim_count
		_append_triangle(
			out_indices, out_vertices, inset_start + i, inset_start + next, center_index, normal
		)
	if out_indices.is_empty():
		return false

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out_vertices
	arrays[Mesh.ARRAY_NORMAL] = out_normals
	arrays[Mesh.ARRAY_TEX_UV] = out_uvs
	arrays[Mesh.ARRAY_BONES] = out_bones
	arrays[Mesh.ARRAY_WEIGHTS] = out_weights
	arrays[Mesh.ARRAY_INDEX] = out_indices
	var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if bones_per_vertex == 8 else 0
	body_cap_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	body_cap_mesh.surface_set_material(body_cap_mesh.get_surface_count() - 1, material)
	return true


## Removes the severed subtree's influences from one source vertex and
## renormalises onto the bones that stayed. A vertex that was entirely owned by
## the leaving limb is pinned to the parent bind, which is how the mixed
## triangles on the retained shell already stay closed. The splitter builds the
## same skin for a new split vertex, so the weight rule has one owner.
func _retargeted_skin(
	source: int,
	bones_per_vertex: int,
	bones: PackedInt32Array,
	weights: PackedFloat32Array,
	bind_to_bone: Array,
	bone_set: Dictionary,
	fallback_bind: int
) -> Dictionary:
	var start := source * bones_per_vertex
	if start < 0 or start + bones_per_vertex > bones.size():
		return {}
	if start + bones_per_vertex > weights.size():
		return {}
	var slots_bones := PackedInt32Array()
	var slots_weights := PackedFloat32Array()
	slots_bones.resize(bones_per_vertex)
	slots_weights.resize(bones_per_vertex)
	for k in bones_per_vertex:
		slots_bones[k] = bones[start + k]
		slots_weights[k] = weights[start + k]
	return retarget_weights(
		bones_per_vertex, slots_bones, slots_weights, bind_to_bone, bone_set, fallback_bind
	)


## The one weight rule, taking exactly one vertex's slots so the splitter can
## retarget a synthetic split vertex with it too.
static func retarget_weights(
	bones_per_vertex: int,
	source_bones: PackedInt32Array,
	source_weights: PackedFloat32Array,
	bind_to_bone: Array,
	bone_set: Dictionary,
	fallback_bind: int
) -> Dictionary:
	var kept_bones := PackedInt32Array()
	var kept_weights := PackedFloat32Array()
	var total := 0.0
	for k in bones_per_vertex:
		var bind_idx := source_bones[k]
		var bone_idx := (
			int(bind_to_bone[bind_idx])
			if bind_idx >= 0 and bind_idx < bind_to_bone.size()
			else -1
		)
		if bone_set.has(bone_idx):
			continue
		kept_bones.append(bind_idx)
		kept_weights.append(source_weights[k])
		total += source_weights[k]
	var out_bones := PackedInt32Array()
	var out_weights := PackedFloat32Array()
	out_bones.resize(bones_per_vertex)
	out_weights.resize(bones_per_vertex)
	if total <= 0.0001:
		out_bones[0] = fallback_bind
		out_weights[0] = 1.0
		return {"bones": out_bones, "weights": out_weights}
	for k in bones_per_vertex:
		if k < kept_bones.size():
			out_bones[k] = kept_bones[k]
			out_weights[k] = kept_weights[k] / total
		else:
			out_bones[k] = 0
			out_weights[k] = 0.0
	return {"bones": out_bones, "weights": out_weights}


func _append_skin_slots(
	out_bones: PackedInt32Array,
	out_weights: PackedFloat32Array,
	skin: Dictionary,
	bones_per_vertex: int
) -> void:
	var skin_bones: PackedInt32Array = skin["bones"]
	var skin_weights: PackedFloat32Array = skin["weights"]
	for k in bones_per_vertex:
		out_bones.append(skin_bones[k])
		out_weights.append(skin_weights[k])


## Returns the area-weighted centroid of triangle meshes in their local space.
## The signed-volume centroid from AR3D Mesh Tools was prototyped here, but the
## extracted shells are not reliably watertight, so the surface centroid is the
## robust choice for a custom centre of mass.
static func surface_centroid(meshes: Array) -> Dictionary:
	var total_area := 0.0
	var weighted := Vector3.ZERO
	for mesh in meshes:
		var face_mesh := mesh as Mesh
		if face_mesh == null:
			continue
		for surface_idx in face_mesh.get_surface_count():
			if face_mesh.surface_get_primitive_type(surface_idx) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arrays: Array = face_mesh.surface_get_arrays(surface_idx)
			if arrays.is_empty():
				continue
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if vertices.is_empty():
				continue
			var indices: PackedInt32Array = (
				arrays[Mesh.ARRAY_INDEX]
				if arrays[Mesh.ARRAY_INDEX] != null
				else PackedInt32Array()
			)
			if indices.is_empty():
				for i in range(0, vertices.size() - 2, 3):
					var a := vertices[i]
					var b := vertices[i + 1]
					var c := vertices[i + 2]
					var area := (b - a).cross(c - a).length() * 0.5
					total_area += area
					weighted += (a + b + c) / 3.0 * area
				continue
			for i in range(0, indices.size() - 2, 3):
				var ia := indices[i]
				var ib := indices[i + 1]
				var ic := indices[i + 2]
				if ia >= vertices.size() or ib >= vertices.size() or ic >= vertices.size():
					continue
				var a := vertices[ia]
				var b := vertices[ib]
				var c := vertices[ic]
				var area := (b - a).cross(c - a).length() * 0.5
				total_area += area
				weighted += (a + b + c) / 3.0 * area
	if total_area < 0.0000001:
		return {"valid": false, "centroid": Vector3.ZERO}
	return {"valid": true, "centroid": weighted / total_area}


func _weld_boundary_edges(
	boundary_edges: Array[Vector2i],
	vertices: PackedVector3Array,
	dominant: PackedInt32Array,
	kept_sources: Dictionary,
	all_sources: Dictionary,
	mesh_xform: Transform3D,
	pose_delta_provider: Callable,
	pose_cache: Dictionary,
	world_override: Dictionary = {}
) -> Dictionary:
	var ids := {}
	var points := {}
	var sources := {}
	var welded := {}
	for edge in boundary_edges:
		var point_a := _world_vertex(
			edge.x, dominant, vertices, mesh_xform, pose_delta_provider, pose_cache, world_override
		)
		var point_b := _world_vertex(
			edge.y, dominant, vertices, mesh_xform, pose_delta_provider, pose_cache, world_override
		)
		var key_a := GoreMath.position_key(point_a)
		var key_b := GoreMath.position_key(point_b)
		var source_a := _skin_source(key_a, kept_sources, all_sources)
		var source_b := _skin_source(key_b, kept_sources, all_sources)
		if not ids.has(key_a):
			var id_a_new := points.size()
			ids[key_a] = id_a_new
			points[id_a_new] = point_a
			sources[id_a_new] = source_a
		elif source_a >= 0:
			sources[ids[key_a]] = source_a
		if not ids.has(key_b):
			var id_b_new := points.size()
			ids[key_b] = id_b_new
			points[id_b_new] = point_b
			sources[id_b_new] = source_b
		elif source_b >= 0:
			sources[ids[key_b]] = source_b
		var id_a: int = ids[key_a]
		var id_b: int = ids[key_b]
		if id_a == id_b:
			continue
		welded[GoreMath.edge_key(id_a, id_b)] = true
	var welded_edges: Array[Vector2i] = []
	for edge in welded:
		welded_edges.append(edge)
	return {"edges": welded_edges, "points": points, "sources": sources}


## Prefer the retained copy of a boundary position (it is guaranteed to share the
## body's skinning), then fall back to the removed copy: it still carries the
## original bind indices and weights, which the body cap retargets.
func _skin_source(key: Vector3i, kept_sources: Dictionary, all_sources: Dictionary) -> int:
	if kept_sources.has(key):
		return int(kept_sources[key])
	if all_sources.has(key):
		return int(all_sources[key])
	return -1


func _world_vertex(
	vertex_index: int,
	dominant: PackedInt32Array,
	vertices: PackedVector3Array,
	mesh_xform: Transform3D,
	pose_delta_provider: Callable,
	pose_cache: Dictionary,
	world_override: Dictionary = {}
) -> Vector3:
	# A split vertex's rest position is solved through the blended retained skin,
	# which no single dominant bone reproduces. The splitter publishes the exact
	# plane position instead, so both caps meet on the same curve.
	if world_override.has(vertex_index):
		return world_override[vertex_index]
	if vertex_index < 0 or vertex_index >= vertices.size():
		return mesh_xform.origin
	var bone_idx := dominant[vertex_index] if vertex_index < dominant.size() else -1
	var delta := Transform3D.IDENTITY
	if bone_idx >= 0:
		if not pose_cache.has(bone_idx):
			pose_cache[bone_idx] = pose_delta_provider.call(bone_idx) as Transform3D
		delta = pose_cache[bone_idx]
	return mesh_xform * (delta * vertices[vertex_index])


func _append_fallback_disk(
	cap_vertices: PackedVector3Array,
	cap_normals: PackedVector3Array,
	cap_uvs: PackedVector2Array,
	cap_indices: PackedInt32Array,
	fallback_points: PackedVector3Array,
	centroid: Vector3,
	min_point: Vector3,
	max_point: Vector3,
	max_radius: float = 0.0
) -> void:
	var center := centroid
	if not fallback_points.is_empty():
		# Average the actual cut points only. Starting from the limb centroid
		# and dividing by count + 1 pulled the fallback disk away from the cut.
		center = Vector3.ZERO
		for point in fallback_points:
			center += point
		center /= float(fallback_points.size())
	var normal := _best_fit_normal(fallback_points, center)
	if normal.length_squared() < 0.000001:
		normal = Vector3.UP
	if normal.dot(center - centroid) < 0.0:
		normal = -normal
	var tangent := _tangent_for(normal)
	var bitangent := normal.cross(tangent).normalized()
	var radius := maxf(0.018, (max_point - min_point).length() * 0.09)
	for point in fallback_points:
		radius = maxf(radius, (point - center).length() * 1.05)
	# The fallback disk is the last cover for a hole the loop triangulation
	# missed; on the head cut it must stay inside the flesh neck and not grow
	# over the collar, exactly like the loop cap above.
	if max_radius > 0.0:
		radius = minf(radius, max_radius)
	var segments := 14
	var center_index := cap_vertices.size()
	cap_vertices.append(center)
	cap_normals.append(normal)
	cap_uvs.append(Vector2(0.5, 0.5))
	for segment in segments:
		var angle := TAU * float(segment) / float(segments)
		var irregular := 1.0 + sin(angle * 5.0 + 1.7) * 0.065
		cap_vertices.append(
			center
			+ tangent * cos(angle) * radius * irregular
			+ bitangent * sin(angle) * radius * irregular
		)
		cap_normals.append(normal)
		cap_uvs.append(Vector2(0.5, 0.5) + Vector2(cos(angle), sin(angle)) * 0.5 * irregular)
	for segment in segments:
		_append_triangle(
			cap_indices,
			cap_vertices,
			center_index,
			center_index + 1 + segment,
			center_index + 1 + (segment + 1) % segments,
			normal
		)


func _append_triangle(
	indices: PackedInt32Array,
	vertices: PackedVector3Array,
	a: int,
	b: int,
	c: int,
	normal: Vector3
) -> void:
	if a < 0 or b < 0 or c < 0:
		return
	if a >= vertices.size() or b >= vertices.size() or c >= vertices.size():
		return
	var facing := (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a])
	if facing.dot(normal) < 0.0:
		indices.append(a)
		indices.append(c)
		indices.append(b)
	else:
		indices.append(a)
		indices.append(b)
		indices.append(c)


## Chains the welded boundary graph into closed loops and open paths. An open
## path is extended in both directions from its starting edge, so every
## disjoint branch is returned separately and can receive its own cap.
func _chain_boundary_paths(boundary_edges: Array[Vector2i]) -> Dictionary:
	var adjacency := {}
	var unused := {}
	var degree := {}
	for edge in boundary_edges:
		if edge.x == edge.y:
			continue
		if not adjacency.has(edge.x):
			adjacency[edge.x] = []
		if not adjacency.has(edge.y):
			adjacency[edge.y] = []
		adjacency[edge.x].append(edge.y)
		adjacency[edge.y].append(edge.x)
		unused[edge] = true
		degree[edge.x] = int(degree.get(edge.x, 0)) + 1
		degree[edge.y] = int(degree.get(edge.y, 0)) + 1
	var branch_vertices := {}
	for vertex in degree:
		if int(degree[vertex]) > 2:
			branch_vertices[vertex] = true

	var loops: Array[PackedInt32Array] = []
	var paths: Array[PackedInt32Array] = []
	for start_edge in boundary_edges:
		if not unused.has(start_edge):
			continue
		unused.erase(start_edge)
		var path: Array[int] = [start_edge.x, start_edge.y]
		var current := start_edge.y
		var closed := false
		var guard := 0
		while guard < boundary_edges.size() + 2:
			guard += 1
			var next := _take_unused_neighbor(adjacency, unused, current)
			if next < 0:
				break
			if next == path[0]:
				closed = true
				break
			path.append(next)
			current = next
		if closed:
			if path.size() >= 3:
				loops.append(PackedInt32Array(path))
			continue

		# The forward walk stopped at one end. Walk the other direction from the
		# original edge; the combined path is the whole open branch.
		var lead: Array[int] = []
		current = start_edge.x
		guard = 0
		while guard < boundary_edges.size() + 2:
			guard += 1
			var next := _take_unused_neighbor(adjacency, unused, current)
			if next < 0:
				break
			lead.append(next)
			current = next
		var combined: Array[int] = []
		for i in range(lead.size() - 1, -1, -1):
			combined.append(lead[i])
		combined.append_array(path)
		if combined.size() >= 2:
			for part in _split_branch_paths(PackedInt32Array(combined), branch_vertices):
				paths.append(part)
	return {"loops": loops, "paths": paths}


## A boundary graph with a shared junction can put two arms into one trail.
## Split that trail at its branch vertices so each arm is capped separately.
func _split_branch_paths(
	path: PackedInt32Array, branch_vertices: Dictionary
) -> Array[PackedInt32Array]:
	var parts: Array[PackedInt32Array] = []
	if path.size() < 2 or branch_vertices.is_empty():
		parts.append(path)
		return parts
	var start := 0
	for i in range(1, path.size() - 1):
		if branch_vertices.has(path[i]):
			var part := path.slice(start, i + 1)
			if part.size() >= 2:
				parts.append(part)
			start = i
	var tail := path.slice(start, path.size())
	if tail.size() >= 2:
		parts.append(tail)
	return parts


func _take_unused_neighbor(adjacency: Dictionary, unused: Dictionary, current: int) -> int:
	for candidate in adjacency.get(current, []):
		var key := GoreMath.edge_key(current, candidate)
		if unused.has(key):
			unused.erase(key)
			return candidate
	return -1


func _loop_normal(points: PackedVector3Array, center: Vector3) -> Vector3:
	var normal := Vector3.ZERO
	for i in points.size():
		var a := points[i] - center
		var b := points[(i + 1) % points.size()] - center
		normal += a.cross(b)
	return normal.normalized()


## Unordered fallback points cannot be trusted to wind consistently, so fit a
## plane instead. Power iteration on `trace(I) - covariance` finds the normal
## with the smallest variance without adding a matrix-eigenvalue dependency.
func _best_fit_normal(points: PackedVector3Array, center: Vector3) -> Vector3:
	if points.size() < 3:
		return Vector3.ZERO
	var cxx := 0.0
	var cxy := 0.0
	var cxz := 0.0
	var cyy := 0.0
	var cyz := 0.0
	var czz := 0.0
	for point in points:
		var d := point - center
		cxx += d.x * d.x
		cxy += d.x * d.y
		cxz += d.x * d.z
		cyy += d.y * d.y
		cyz += d.y * d.z
		czz += d.z * d.z
	var trace := cxx + cyy + czz
	if trace < 0.0000001:
		return Vector3.ZERO
	var covariance := Basis(
		Vector3(cxx, cxy, cxz), Vector3(cxy, cyy, cyz), Vector3(cxz, cyz, czz)
	)
	var best := Vector3.ZERO
	var best_variance := INF
	for seed in [Vector3.UP, Vector3.RIGHT, Vector3.FORWARD, Vector3(0.37, 0.52, 0.77)]:
		var candidate: Vector3 = seed
		candidate = candidate.normalized()
		for _iteration in 10:
			var next := trace * candidate - covariance * candidate
			if next.length_squared() < 0.0000001:
				break
			candidate = next.normalized()
		var variance := candidate.dot(covariance * candidate)
		if variance < best_variance:
			best_variance = variance
			best = candidate
	return best if best.length_squared() > 0.5 else Vector3.ZERO


func _tangent_for(normal: Vector3) -> Vector3:
	var tangent := normal.cross(Vector3.UP)
	if tangent.length_squared() < 0.0001:
		tangent = normal.cross(Vector3.RIGHT)
	return tangent.normalized()


func _polygon_area(points: PackedVector2Array) -> float:
	var area := 0.0
	for i in points.size():
		area += points[i].cross(points[(i + 1) % points.size()])
	return area * 0.5

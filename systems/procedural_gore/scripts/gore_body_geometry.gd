class_name GoreBodyGeometry
extends RefCounted

## Turns the skinned body mesh into a retained body mesh and a detached gib
## mesh for one bone subtree. `GoreMeshSplitter` owns the plane cut: it splits
## every triangle at the sever plane, interpolates the skin for the new vertices
## and emits the boundary loops. This class owns the rig reads (the mesh
## transform, the skin's bind mapping and the pose delta), the cut-cover build
## and the final collision hull. It is the only code that reads the skinned
## arrays.

var _dummy: GoreDummy
var _cut_cap_builder := GoreCutCapBuilder.new()
## bone index -> the skin's bind pose (vertex space -> bone space). `GoreRig`
## has baked the body onto one skin whose binds are the rest pose's inverse,
## so the pose delta is `bone_pose * bind` and the mesh is in metres.
var _bind_pose_by_bone: Dictionary = {}
## [vertex, normal] of the intact garment -> where its lining corner sits,
## as an offset from the vertex in metres. The offset runs along the first
## direction that has garment behind it (-normal, +normal for a one-sided
## panel, the faces' own normals, then -normal tilted, for a rim vertex) and
## is no deeper than the inset or half that distance, so the lining cannot
## come out of the far side of a lip, a strap or a sole. A vertex with no entry (one a cut created, or one with
## garment in no direction) takes the full inset along -normal.
var _lining_offset: Dictionary = {}


func _init(dummy: GoreDummy) -> void:
	_dummy = dummy


## Split `region` at `sever_root_idx` into the gib mesh and the retained
## surfaces. `ownership` is the per-bone whole-triangle rule for a limb cut;
## `head_ownership` keeps a whole surface on the retained body when its lowest
## point is more than 0.12 m below the cut, so a head cut leaves the vest
## collar with the torso and the gib lid is the flesh-neck cap.
func extract(
	bone_set: Dictionary,
	cap_material: Material = null,
	fallback_bone_idx: int = -1,
	body_cap_material: Material = null,
	cut_frame: Dictionary = {},
	ownership: bool = false,
	cap_radius_limit: float = 0.0,
	head_ownership: bool = false
) -> Dictionary:
	var mesh_instance := _dummy.mesh_instance
	var skeleton := _dummy.skeleton
	if mesh_instance == null or mesh_instance.skin == null or cut_frame.is_empty():
		return {}
	var skin := mesh_instance.skin
	var bind_to_bone: Array[int] = []
	var bone_to_bind := {}
	_bind_pose_by_bone.clear()
	for bind_idx in skin.get_bind_count():
		var mapped := skin.get_bind_bone(bind_idx)
		if mapped < 0:
			mapped = skeleton.find_bone(StringName(
				GorePoseSync.normalize_bone_name(String(skin.get_bind_name(bind_idx)))
			))
		bind_to_bone.append(mapped)
		if mapped >= 0:
			_bind_pose_by_bone[mapped] = skin.get_bind_pose(bind_idx)
			bone_to_bind[mapped] = bind_idx

	var mesh_xform := mesh_instance.global_transform
	var cut_center: Vector3 = cut_frame.get("center_world", Vector3.ZERO)
	var cut_axis: Vector3 = cut_frame.get("axis_world", Vector3.UP)
	var gib_mesh := ArrayMesh.new()
	var body_mesh := ArrayMesh.new()
	var gib_points := PackedVector3Array()
	var min_point := Vector3(INF, INF, INF)
	var max_point := Vector3(-INF, -INF, -INF)
	var cap_surfaces: Array[Dictionary] = []
	var cut_loops: Array = []
	var bridge_surfaces: Array[int] = []

	for surface_idx in mesh_instance.mesh.get_surface_count():
		var arrays := mesh_instance.mesh.surface_get_arrays(surface_idx)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if vertices.is_empty():
			continue
		var bones: PackedInt32Array = (
			arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
		)
		var weights: PackedFloat32Array = (
			arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
		)
		var normals: PackedVector3Array = (
			arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		)
		var uvs: PackedVector2Array = (
			arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		)
		var surface_material := mesh_instance.mesh.surface_get_material(surface_idx)
		if surface_material != null and surface_material.has_meta(&"gore_lining"):
			# The lining is rebuilt from the body the cut kept (see
			# `append_lining`), so its pre-cut triangles are not split here.
			# A lining copied before the cut can keep the limb's triangles
			# the garment gave to the gib, and that sheet is the red layer
			# an opening shows instead of solid flesh.
			continue
		var vertex_count := vertices.size()

		# FBX meshes from this rig use 8 influences per vertex, not 4. Read the
		# stride from the arrays instead of assuming a fixed layout.
		var bones_per_vertex := 4
		bones_per_vertex = maxi(1, bones.size() / vertex_count)
		if weights.size() / vertex_count < bones_per_vertex:
			bones_per_vertex = maxi(1, weights.size() / vertex_count)
		var dominant := PackedInt32Array()
		dominant.resize(vertex_count)
		var world_vertices := PackedVector3Array()
		world_vertices.resize(vertex_count)
		var pose_cache := {}
		for vi in vertex_count:
			var best_weight := -1.0
			var best_bind := -1
			for weight_slot in bones_per_vertex:
				var slot := vi * bones_per_vertex + weight_slot
				if slot >= weights.size() or slot >= bones.size():
					break
				if weights[slot] > best_weight:
					best_weight = weights[slot]
					best_bind = bones[slot]
			dominant[vi] = (
				bind_to_bone[best_bind]
				if best_bind >= 0 and best_bind < bind_to_bone.size()
				else -1
			)
			world_vertices[vi] = (
				mesh_xform * (_bone_pose_delta(dominant[vi], pose_cache) * vertices[vi])
			)

		# An ownership cut only splits a surface that carries the limb. A surface
		# with none of that weight, such as the head, stays whole. The splitter
		# drops a surface that produced no gib triangles, which would take the
		# head off with the arm.
		if ownership:
			var carries_limb := false
			for bone_idx in dominant:
				if bone_set.has(bone_idx):
					carries_limb = true
					break
			if not carries_limb:
				body_mesh.add_surface_from_arrays(
					Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _surface_flags(arrays, bones_per_vertex)
				)
				body_mesh.surface_set_material(
					body_mesh.get_surface_count() - 1,
					mesh_instance.mesh.surface_get_material(surface_idx)
				)
				continue
		# A neck cut crosses the shirt collar as well as the neck skin. A surface
		# with no sever-bone weight whose lowest point is more than 0.12 m below
		# the cut is clothing, so it stays whole on the body. A surface that
		# still carries the head (including the single shell left by an earlier
		# region cut) is plane-cut, or the head would stay on the neck.
		if not ownership and head_ownership:
			var carries_sever_bone := false
			for bone_idx in dominant:
				if bone_set.has(bone_idx):
					carries_sever_bone = true
					break
			var surface_min_y := INF
			if not carries_sever_bone:
				for world_vertex in world_vertices:
					surface_min_y = minf(surface_min_y, world_vertex.y)
			if not carries_sever_bone and surface_min_y < cut_center.y - 0.12:
				body_mesh.add_surface_from_arrays(
					Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _surface_flags(arrays, bones_per_vertex)
				)
				body_mesh.surface_set_material(
					body_mesh.get_surface_count() - 1,
					mesh_instance.mesh.surface_get_material(surface_idx)
				)
				continue
		var surface_ownership := ownership
		var fallback_bind := int(bone_to_bind.get(fallback_bone_idx, -1))
		var split := GoreMeshSplitter.split_surface(
			arrays,
			world_vertices,
			dominant,
			bones,
			weights,
			bones_per_vertex,
			bind_to_bone,
			bone_set,
			fallback_bind,
			mesh_xform,
			Callable(self, "_pose_delta_for_cap"),
			cut_center,
			cut_axis,
			surface_ownership
		)
		if split.is_empty():
			continue

		var gib_surface: Dictionary = split["gib"]
		var gib_vertices: PackedVector3Array = gib_surface["vertices"]
		var gib_indices: PackedInt32Array = gib_surface["indices"]
		if not gib_vertices.is_empty() and not gib_indices.is_empty():
			var gib_arrays: Array = []
			gib_arrays.resize(Mesh.ARRAY_MAX)
			gib_arrays[Mesh.ARRAY_VERTEX] = gib_vertices
			gib_arrays[Mesh.ARRAY_NORMAL] = gib_surface["normals"]
			gib_arrays[Mesh.ARRAY_TEX_UV] = gib_surface["uvs"]
			gib_arrays[Mesh.ARRAY_INDEX] = gib_indices
			gib_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, gib_arrays)
			gib_mesh.surface_set_material(
				gib_mesh.get_surface_count() - 1,
				mesh_instance.mesh.surface_get_material(surface_idx)
			)
			# The bridge ring is garment surface that left with the limb; drawn
			# in the garment atlas it reads as a flap of shirt hanging off the
			# cut, so it is its own surface in the cut's meat material. The
			# triangles stay, because they are what closes the seam loop.
			var bridge_indices: PackedInt32Array = gib_surface["bridge_indices"]
			if cap_material != null and not bridge_indices.is_empty():
				var bridge_arrays := gib_arrays.duplicate()
				bridge_arrays[Mesh.ARRAY_INDEX] = bridge_indices
				gib_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bridge_arrays)
				gib_mesh.surface_set_material(gib_mesh.get_surface_count() - 1, cap_material)
				bridge_surfaces.append(gib_mesh.get_surface_count() - 1)
			gib_points.append_array(split["gib_points"])
			min_point = min_point.min(split["gib_min"])
			max_point = max_point.max(split["gib_max"])

		var body_arrays: Variant = split["body"]
		if body_arrays != null:
			var kept_vertices: PackedVector3Array = body_arrays[Mesh.ARRAY_VERTEX]
			if not kept_vertices.is_empty():
				body_mesh.add_surface_from_arrays(
					Mesh.PRIMITIVE_TRIANGLES,
					body_arrays,
					[],
					{},
					_surface_flags(body_arrays, bones_per_vertex)
				)
				body_mesh.surface_set_material(
					body_mesh.get_surface_count() - 1,
					mesh_instance.mesh.surface_get_material(surface_idx)
				)

		var cap: Dictionary = split["cap"]
		if not cap.is_empty():
			cap_surfaces.append(cap)
		cut_loops.append_array(split["cut_loops"])

	if body_mesh.get_surface_count() == 0 or gib_points.is_empty():
		return {}

	# Move the gib geometry into local space around a stable centre of mass.
	var centroid := (min_point + max_point) * 0.5
	var cap_mesh: ArrayMesh = null
	var body_cap_mesh: ArrayMesh = null
	var cap_points := PackedVector3Array()
	var body_fallback_loops: Array = []
	if cap_material != null and not cap_surfaces.is_empty():
		# A skinned body cap is a lid fitted to the cut loop, so it belongs to a
		# plane cut. On an ownership seam the loop is the whole torn boundary of
		# the limb, and a lid over it was wider than the socket the retained
		# body's dish is gated to; the bowl closes that seam instead.
		var cap_result := _cut_cap_builder.build(
			cap_surfaces,
			mesh_xform,
			Callable(self, "_pose_delta_for_cap"),
			centroid,
			min_point,
			max_point,
			cap_material,
			mesh_instance.mesh.get_aabb().get_center(),
			null if ownership else body_cap_material,
			cap_radius_limit
		)
		cap_mesh = cap_result.get("cap_mesh") as ArrayMesh
		cap_points = cap_result.get("cap_points", PackedVector3Array())
		body_fallback_loops = cap_result.get("body_fallback_loops", [])
		body_cap_mesh = cap_result.get("body_cap_mesh") as ArrayMesh
	var local_points := PackedVector3Array()
	local_points.resize(gib_points.size())
	for i in gib_points.size():
		local_points[i] = gib_points[i] - centroid
	gib_mesh = _offset_mesh_vertices(gib_mesh, centroid)
	if not bridge_surfaces.is_empty():
		# The spawner skips the skin override on these, so the ring keeps the
		# cut's meat material instead of the garment atlas.
		gib_mesh.set_meta(&"gib_meat_surfaces", PackedInt32Array(bridge_surfaces))
	if cap_mesh != null:
		cap_mesh = _offset_mesh_vertices(cap_mesh, centroid)
	# Decimate the skin surface here once, then append every cap vertex. Doing
	# the sampling later on the combined list could skip the small cap set and
	# leave the visual cut face out of the physical hull.
	var collision_points := PackedVector3Array()
	var gib_step := maxi(1, int(ceil(local_points.size() / 80.0)))
	for i in range(0, local_points.size(), gib_step):
		collision_points.append(local_points[i])
	for i in cap_points.size():
		collision_points.append(cap_points[i] - centroid)

	# A capped gib gets an area-weighted surface centroid as its custom centre
	# of mass, so a tumbling limb turns around its meat rather than its
	# bounding-box centre. AR3D Mesh Tools' signed-volume centroid was
	# prototyped and rejected here: clothing and open accessory surfaces make
	# the extracted shell too unreliable for a volumetric centre.
	var center_of_mass := Vector3.ZERO
	var has_measure := false
	if cap_mesh != null:
		var measured := GoreCutCapBuilder.surface_centroid([gib_mesh, cap_mesh])
		if bool(measured.get("valid", false)):
			var candidate: Vector3 = measured["centroid"]
			var bounds := gib_mesh.get_aabb()
			if bounds.has_point(candidate):
				center_of_mass = candidate
				has_measure = true

	# A carved shell can retain a triangle whose third index was never remapped
	# and resolves to the mesh origin. On screen that is a razor-thin black wedge
	# stretching across the room, which the previous captures show as a floating
	# triangle with a line. No triangle on a 1.75 m rig is legitimately a metre
	# long, so dropping those edges is safe.
	# Both meshes are in world metres: the gib was built from the extracted
	# vertices, and `GoreRig` leaves the body's skin in the rig's rest space.
	gib_mesh = _drop_runaway_triangles(gib_mesh, 0.9)
	body_mesh = _drop_runaway_triangles(body_mesh, 0.9)
	# Cap meshes are built by GoreCutCapBuilder with their own arrays and
	# primitive layout; do not rebuild them here (that path errored on caps
	# whose vertex/weight arrays do not round-trip through
	# add_surface_from_arrays).

	return {
		"gib_mesh": gib_mesh,
		"body_mesh": body_mesh,
		"cap_mesh": cap_mesh,
		"body_cap_mesh": body_cap_mesh,
		"centroid": centroid,
		"points": local_points,
		"collision_points": collision_points,
		"body_fallback_loops": body_fallback_loops,
		"cut_loops": cut_loops,
		"center_of_mass": center_of_mass,
		"has_measure": has_measure,
	}

## The flesh under the clothes. The character is a one-face shell: the
## shirt, trousers and skin are the outermost surface and there is no body
## behind them, so an opening looked into the garment's own backface. This
## appends one copy of every triangle, moved inward along its vertex normals
## with the winding and the normals flipped, so the inside of the garment is
## the body it should be hiding. `inset_meters` is scaled by the mesh's own
## height over 1.75 m, so a taller or shorter rig keeps the same depth.


func flesh_lining(source: ArrayMesh, material: Material, inset_meters: float) -> ArrayMesh:
	if source != null:
		_measure_lining_offsets(source, maxf(inset_meters, 0.0) * source.get_aabb().size.y / 1.75)
	var lined := append_lining(source, material, inset_meters)
	if lined != null:
		material.set_meta(&"gore_lining", true)
	return lined


## Returns a copy of `source` that keeps every garment surface and appends one
## inward flesh shell per surface. `inset_meters` is scaled by the mesh's own
## height over 1.75 m, so a taller or shorter rig keeps the same depth. Null
## when no shell could be built, so a source with no skinned arrays is left
## unlined rather than copied twice.
func append_lining(source: ArrayMesh, material: Material, inset_meters: float) -> ArrayMesh:
	if source == null or material == null or source.get_surface_count() == 0:
		return null
	var height := source.get_aabb().size.y
	if height <= 0.0001:
		return null
	var inset := maxf(inset_meters, 0.0) * height / 1.75
	var lined := ArrayMesh.new()
	var lined_surfaces := 0
	for surface_idx in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface_idx)
		var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not vertex_value is PackedVector3Array:
			continue
		var vertex_count := (vertex_value as PackedVector3Array).size()
		if vertex_count == 0:
			continue
		# FBX meshes from this rig use 8 influences per vertex, not 4. Read
		# the stride from the arrays instead of assuming a fixed layout, and
		# pass it back so the skinned copy keeps its bone weights.
		var bones_per_vertex := 4
		var bones_value: Variant = arrays[Mesh.ARRAY_BONES]
		if bones_value is PackedInt32Array and not (bones_value as PackedInt32Array).is_empty():
			bones_per_vertex = maxi(
				1, (bones_value as PackedInt32Array).size() / vertex_count
			)
		# Bind position, once. Skinning runs before vertex(), so the wound
		# ellipsoid is stored in this channel and not in a per-frame uniform.
		arrays[Mesh.ARRAY_CUSTOM0] = _bind_custom(vertex_value)
		var flags := _surface_flags(arrays, bones_per_vertex)
		lined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		lined.surface_set_material(
			lined.get_surface_count() - 1, source.surface_get_material(surface_idx)
		)
		var lining := _inward_shell(arrays, inset, bones_per_vertex, height * 0.12)
		if lining.is_empty():
			continue
		lined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, lining, [], {}, flags)
		lined.surface_set_material(lined.get_surface_count() - 1, material)
		lined_surfaces += 1
	if lined_surfaces == 0:
		return null
	return lined


## Fills `_lining_offset` from the intact garment for an `inset` in metres.
## It is measured once, on the whole body: after a cut the ray of a vertex
## near the opening would leave through the hole and read the wrong side.
func _measure_lining_offsets(source: ArrayMesh, inset: float) -> void:
	_lining_offset.clear()
	var height := source.get_aabb().size.y
	if height <= 0.0001 or inset <= 0.0:
		return
	# Geometry3D's ray test treats a determinant under a fixed 1e-5 as
	# parallel, so the millimetre triangles of the face and fingers are missed
	# at metre scale; the faces are measured at a scale where every triangle
	# clears it.
	var scale := 1000.0 / height
	var faces := PackedVector3Array()
	# position -> the unit normals of the faces that touch it, for a rim
	# vertex whose own normal finds no garment on either side.
	var face_normals := {}
	for surface_idx in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface_idx)
		var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not vertex_value is PackedVector3Array:
			continue
		var vertices := vertex_value as PackedVector3Array
		var indices := PackedInt32Array()
		var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
		if index_value is PackedInt32Array:
			indices = index_value
		if indices.is_empty():
			for i in vertices.size():
				indices.append(i)
		for t in range(0, indices.size() - 2, 3):
			var corners: Array[Vector3] = [
				vertices[indices[t]], vertices[indices[t + 1]], vertices[indices[t + 2]]
			]
			var normal: Vector3 = (corners[1] - corners[0]).cross(corners[2] - corners[0])
			for corner in corners:
				faces.append(corner * scale)
				if normal.length_squared() > 0.0:
					if not face_normals.has(corner):
						face_normals[corner] = []
					face_normals[corner].append(normal.normalized())
	var tree := TriangleMesh.new()
	if faces.is_empty() or not tree.create_from_faces(faces):
		return
	# Rays start 0.05 mm off their origin so they do not hit the triangles
	# that share it.
	var start := 0.00005 * scale
	for surface_idx in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface_idx)
		var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
		var normal_value: Variant = arrays[Mesh.ARRAY_NORMAL]
		if not vertex_value is PackedVector3Array or not normal_value is PackedVector3Array:
			continue
		var vertices := vertex_value as PackedVector3Array
		var normals := normal_value as PackedVector3Array
		if normals.size() != vertices.size():
			continue
		for i in vertices.size():
			var key := [vertices[i], normals[i]]
			if _lining_offset.has(key) or normals[i].length_squared() < 0.000001:
				continue
			var normal := normals[i].normalized()
			var candidates: Array[Vector3] = [-normal, normal]
			for face_normal in face_normals.get(vertices[i], []):
				candidates.append(face_normal as Vector3)
				candidates.append(-(face_normal as Vector3))
			# Last, -normal tilted 10, 20 and 30 degrees in eight headings: a ray
			# along a flat rim (the open sole of a shoe) can miss the garment by
			# a few degrees.
			var side := normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized()
			for tilt_step in range(1, 4):
				for heading_step in 8:
					var axis := side.rotated(normal, TAU * heading_step / 8.0)
					candidates.append((-normal).rotated(axis, deg_to_rad(10.0 * tilt_step)))
			var origin := vertices[i] * scale
			for direction in candidates:
				var hit := tree.intersect_ray(origin + direction * start, direction)
				if hit.is_empty():
					continue
				var depth := minf(
					inset * scale, (hit["position"] as Vector3).distance_to(origin) * 0.5
				)
				# The corner must still see garment along its own normal once it
				# is placed, or it stands outside the body. A ray that only grazes
				# a triangle's edge (barycentric margin under 0.1 %) is not
				# counted: on an open panel rim the next triangle is missing and
				# the same ray misses at another precision.
				var corner: Vector3 = origin + direction * depth
				var through := tree.intersect_ray(corner + direction * start, direction)
				if through.is_empty():
					continue
				var face := int(through["face_index"]) * 3
				var weights := Geometry3D.get_triangle_barycentric_coords(
					through["position"], faces[face], faces[face + 1], faces[face + 2]
				)
				if minf(weights.x, minf(weights.y, weights.z)) < 0.001:
					continue
				_lining_offset[key] = direction * depth / scale
				break


## One inward copy of every triangle in `arrays`: each corner is pushed along
## its own normal, or by its measured `_lining_offset`, the winding is reversed
## and the normals face the way the corner was pushed, into the cavity.
func _inward_shell(
	arrays: Array, inset: float, bones_per_vertex: int, uv_scale: float
) -> Array:
	var vertex_value: Variant = arrays[Mesh.ARRAY_VERTEX]
	var normal_value: Variant = arrays[Mesh.ARRAY_NORMAL]
	if not vertex_value is PackedVector3Array or not normal_value is PackedVector3Array:
		return []
	var vertices := vertex_value as PackedVector3Array
	var normals := normal_value as PackedVector3Array
	if normals.size() != vertices.size():
		return []
	var source_indices := PackedInt32Array()
	var index_value: Variant = arrays[Mesh.ARRAY_INDEX]
	if index_value is PackedInt32Array:
		source_indices = index_value
	if source_indices.is_empty():
		for i in vertices.size():
			source_indices.append(i)
	if source_indices.size() % 3 != 0:
		return []
	var bones := PackedInt32Array()
	var bones_value: Variant = arrays[Mesh.ARRAY_BONES]
	if bones_value is PackedInt32Array:
		bones = bones_value
	var weights := PackedFloat32Array()
	var weights_value: Variant = arrays[Mesh.ARRAY_WEIGHTS]
	if weights_value is PackedFloat32Array:
		weights = weights_value
	if bones.size() != vertices.size() * bones_per_vertex:
		return []
	if weights.size() != vertices.size() * bones_per_vertex:
		return []
	var out_vertices := PackedVector3Array()
	var out_normals := PackedVector3Array()
	var out_uvs := PackedVector2Array()
	var out_bones := PackedInt32Array()
	var out_weights := PackedFloat32Array()
	var out_indices := PackedInt32Array()
	var safe_scale := maxf(uv_scale, 0.0001)
	for i in range(0, source_indices.size() - 2, 3):
		var corners: Array[int] = [source_indices[i], source_indices[i + 1], source_indices[i + 2]]
		var usable := true
		for corner in corners:
			if corner < 0 or corner >= vertices.size():
				usable = false
				break
		if not usable:
			continue
		var base := out_vertices.size()
		for corner in corners:
			var inward: Vector3 = normals[corner]
			if inward.length_squared() < 0.000001:
				inward = Vector3.UP
			inward = inward.normalized()
			var offset: Vector3 = _lining_offset.get(
				[vertices[corner], normals[corner]], -inward * inset
			)
			if offset.length_squared() > 0.0:
				inward = -offset.normalized()
			var point: Vector3 = vertices[corner] + offset
			out_vertices.append(point)
			out_normals.append(-inward)
			out_uvs.append(
				Vector2(0.5, 0.5)
				+ Vector2(point.x + point.z * 0.37, point.y + point.z * 0.61) / safe_scale
			)
			for slot in bones_per_vertex:
				out_bones.append(bones[corner * bones_per_vertex + slot])
				out_weights.append(weights[corner * bones_per_vertex + slot])
		out_indices.append(base)
		out_indices.append(base + 2)
		out_indices.append(base + 1)
	if out_indices.is_empty():
		return []
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = out_vertices
	out[Mesh.ARRAY_NORMAL] = out_normals
	out[Mesh.ARRAY_TEX_UV] = out_uvs
	out[Mesh.ARRAY_BONES] = out_bones
	out[Mesh.ARRAY_WEIGHTS] = out_weights
	out[Mesh.ARRAY_INDEX] = out_indices
	# The lining's bind point is the inset vertex, not the outer shirt vertex.
	out[Mesh.ARRAY_CUSTOM0] = _bind_custom(out_vertices)
	return out


func _collect_edge_uses(vertices: PackedVector3Array, indices: PackedInt32Array, uses: Dictionary) -> void:
	for t in range(0, indices.size() - 2, 3):
		for pair in 3:
			var a := indices[t + pair]
			var b := indices[t + (pair + 1) % 3]
			if a < 0 or b < 0 or a >= vertices.size() or b >= vertices.size():
				continue
			var key := Vector2i(mini(a, b), maxi(a, b))
			uses[key] = int(uses.get(key, 0)) + 1


func _offset_mesh_vertices(source: ArrayMesh, offset: Vector3) -> ArrayMesh:
	var rebuilt := ArrayMesh.new()
	for surface_idx in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface_idx)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in vertices.size():
			vertices[i] = vertices[i] - offset
		arrays[Mesh.ARRAY_VERTEX] = vertices
		rebuilt.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		rebuilt.surface_set_material(
			rebuilt.get_surface_count() - 1, source.surface_get_material(surface_idx)
		)
	for meta in source.get_meta_list():
		rebuilt.set_meta(meta, source.get_meta(meta))
	return rebuilt


func _pose_delta_for_cap(bone_idx: int) -> Transform3D:
	return _bone_pose_delta(bone_idx, {})


## Bind position of the shirt vertex nearest `world_point`. One bone's pose
## delta places the search; the returned point is the vertex's own CUSTOM0, so
## the ellipsoid is centered on the cloth instead of inside the ribcage.
func nearest_surface_bind(bone_idx: int, world_point: Vector3) -> Vector3:
	var fallback: Vector3 = bind_wound(bone_idx, world_point, Vector3.FORWARD)["center"]
	var mesh_instance := _dummy.mesh_instance
	if mesh_instance == null or mesh_instance.mesh == null:
		return fallback
	var delta := _bone_pose_delta(bone_idx, {})
	var skeleton: Skeleton3D = _dummy.skeleton
	var best := fallback
	var best_dist := 999.0
	for surface in mesh_instance.mesh.get_surface_count():
		var arrays := mesh_instance.mesh.surface_get_arrays(surface)
		var custom: Variant = arrays[Mesh.ARRAY_CUSTOM0]
		if not custom is PackedFloat32Array:
			continue
		var packed := custom as PackedFloat32Array
		var count := packed.size() / 4
		var step := maxi(1, count / 500)
		for i in range(0, count, step):
			var bind := Vector3(packed[i * 4], packed[i * 4 + 1], packed[i * 4 + 2])
			var world: Vector3 = skeleton.global_transform * (delta * bind)
			var dist := world.distance_to(world_point)
			if dist < best_dist:
				best_dist = dist
				best = bind
	return best


## World position of a bind point skinned by one bone. Matches the search in
## `nearest_surface_bind`, so a wound center can be put back on the cloth.
func surface_world(bone_idx: int, bind_point: Vector3) -> Vector3:
	var delta := _bone_pose_delta(bone_idx, {})
	return _dummy.skeleton.global_transform * (delta * bind_point)


## Hit point and shot normal in the same bind space CUSTOM0 stores.
## `delta` is rest-to-posed in rig space, so its inverse is the bind point.
func bind_wound(bone_idx: int, world_point: Vector3, world_normal: Vector3) -> Dictionary:
	var skeleton := _dummy.skeleton
	var skel_point: Vector3 = skeleton.global_transform.affine_inverse() * world_point
	var skel_normal: Vector3 = skeleton.global_transform.basis.inverse() * world_normal
	var delta := _bone_pose_delta(bone_idx, {})
	var inv := delta.affine_inverse()
	var direction: Vector3 = inv.basis * skel_normal
	if direction.length_squared() < 0.000001:
		direction = Vector3.FORWARD
	return {"center": inv * skel_point, "forward": direction.normalized()}


static func _bind_custom(points: PackedVector3Array) -> PackedFloat32Array:
	var custom := PackedFloat32Array()
	custom.resize(points.size() * 4)
	for i in points.size():
		var point := points[i]
		custom[i * 4] = point.x
		custom[i * 4 + 1] = point.y
		custom[i * 4 + 2] = point.z
		custom[i * 4 + 3] = 1.0
	return custom


static func _surface_flags(arrays: Array, bones_per_vertex: int) -> int:
	var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if bones_per_vertex == 8 else 0
	if arrays[Mesh.ARRAY_CUSTOM0] is PackedFloat32Array:
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	return flags


func _bone_pose_delta(bone_idx: int, cache: Dictionary) -> Transform3D:
	if cache.has(bone_idx):
		return cache[bone_idx]
	var delta := Transform3D.IDENTITY
	if bone_idx >= 0:
		# The bind maps vertex space onto the bone. After `GoreRig` the bind is
		# the rest pose's inverse, so this product is the ordinary pose delta
		# (rest pose -> posed pose) in the rig's own space.
		var bind_pose: Transform3D = (
			_bind_pose_by_bone[bone_idx]
			if _bind_pose_by_bone.has(bone_idx)
			else _dummy.skeleton.get_bone_global_rest(bone_idx).affine_inverse()
		)
		delta = _dummy._current_bone_pose(bone_idx) * bind_pose
	cache[bone_idx] = delta
	return delta


## Rebuilds a mesh without triangles that span more than `max_edge`. Keeps the
## surface material and every other array (bones/weights on the skinned body).
## `max_edge` is in world metres: `GoreRig` leaves both the gib and the body in
## the rig's rest space. Caps are excluded because their arrays do not
## round-trip through add_surface_from_arrays.
func _drop_runaway_triangles(mesh: ArrayMesh, max_edge: float) -> ArrayMesh:
	if mesh == null or mesh.get_surface_count() == 0:
		return mesh
	if not _has_runaway_triangle(mesh, max_edge):
		return mesh
	var cleaned := ArrayMesh.new()
	for surface in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return mesh
		var arrays := mesh.surface_get_arrays(surface)
		var verts = arrays[Mesh.ARRAY_VERTEX]
		var indices = arrays[Mesh.ARRAY_INDEX]
		if not verts is PackedVector3Array or not indices is PackedInt32Array:
			return mesh
		var source := indices as PackedInt32Array
		if source.is_empty() or source.size() % 3 != 0:
			return mesh
		var kept := PackedInt32Array()
		for i in range(0, source.size() - 2, 3):
			var a: Vector3 = verts[source[i]]
			var b: Vector3 = verts[source[i + 1]]
			var c: Vector3 = verts[source[i + 2]]
			if a.distance_to(b) > max_edge:
				continue
			if b.distance_to(c) > max_edge:
				continue
			if c.distance_to(a) > max_edge:
				continue
			kept.append(source[i])
			kept.append(source[i + 1])
			kept.append(source[i + 2])
		if kept.size() != source.size():
			arrays[Mesh.ARRAY_INDEX] = kept
		cleaned.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		cleaned.surface_set_material(
			cleaned.get_surface_count() - 1, mesh.surface_get_material(surface)
		)
	return cleaned


func _has_runaway_triangle(mesh: ArrayMesh, max_edge: float) -> bool:
	for surface in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arrays := mesh.surface_get_arrays(surface)
		var verts = arrays[Mesh.ARRAY_VERTEX]
		var indices = arrays[Mesh.ARRAY_INDEX]
		if not verts is PackedVector3Array or not indices is PackedInt32Array:
			continue
		var source := indices as PackedInt32Array
		for i in range(0, source.size() - 2, 3):
			var a: Vector3 = verts[source[i]]
			var b: Vector3 = verts[source[i + 1]]
			var c: Vector3 = verts[source[i + 2]]
			if (
				a.distance_to(b) > max_edge
				or b.distance_to(c) > max_edge
				or c.distance_to(a) > max_edge
			):
				return true
	return false

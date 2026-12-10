class_name GoreMeshSplitter
extends RefCounted

## Plane cut of one skinned surface into a detached gib and a retained body.
## The extraction used to hand every triangle to the gib or the body whole, by
## majority of the vertex-dominant bones. A collar triangle with two
## Neck-weighted corners then left with the head, the retained torso kept a
## staircase instead of a boundary curve, and no cap could triangulate it. This
## class cuts the surface at the sever plane instead: every triangle that
## crosses the plane is split, both sides receive the identical split point, and
## each side gets a planar boundary loop from it. Skinning is interpolated for
## each new vertex (union of both endpoint influences, renormalised), then
## retargeted onto the retained bones for the body side.
##
## The gib side is emitted in world space (it becomes a rigid body) and the body
## side in the rig's rest space (it stays skinned). The cap surface is the
## extended source arrays: `GoreCutCapBuilder` builds the world-space gib cap
## from them and the skinned retained cap from the same boundary, so both cuts
## close the same opening. The exact world position of every split vertex is
## published through `world_override`, because a split rest position is solved
## through the blended retained skin, which a single dominant-bone lookup
## cannot reproduce.

const MIN_VERTEX_WEIGHT := 0.000001


## `ownership` cuts by which bone owns each whole triangle instead of by the
## plane. A limb's plane through the joint cuts across the torso, so a shoulder
## or hip sever used to leave a diagonal slab of the whole body with the gib;
## whole-triangle ownership leaves the limb whole and the sleeve, trouser or
## shoulder seam becomes the torn boundary the cover is fitted to. A triangle
## with one or two limb corners leaves with the limb: kept on the body it would
## be pinned to the parent bind and stretch across the empty sleeve as a fin.
## The head and the torso keep the positional plane. On a head cut, a surface
## whose lowest point is more than 0.12 m below the cut goes by whole-triangle
## ownership; a collar wholly above that line can still ride the head, which is
## the open close-up item.
static func split_surface(
	arrays: Array,
	world_vertices: PackedVector3Array,
	dominant: PackedInt32Array,
	bones: PackedInt32Array,
	weights: PackedFloat32Array,
	bones_per_vertex: int,
	bind_to_bone: Array,
	bone_set: Dictionary,
	fallback_bind: int,
	mesh_xform: Transform3D,
	pose_delta: Callable,
	cut_center: Vector3,
	cut_axis: Vector3,
	ownership: bool = false
) -> Dictionary:
	var cut := Cut.new()
	cut.arrays = arrays
	cut.world_vertices = world_vertices
	cut.dominant = dominant
	cut.bones = bones
	cut.weights = weights
	cut.stride = bones_per_vertex
	cut.bind_to_bone = bind_to_bone
	cut.bone_set = bone_set
	cut.fallback_bind = fallback_bind
	cut.mesh_xform = mesh_xform
	cut.pose_delta = pose_delta
	cut.center = cut_center
	cut.axis = cut_axis
	cut.ownership = ownership
	if not cut.prepare():
		return {}
	cut.run()
	return cut.result()


## One surface's cut state. The outer entry point fills the inputs, `prepare`
## validates them and classifies every vertex, `run` walks the triangles and
## `result` assembles the arrays both consumers need.
class Cut:
	extends RefCounted

	var arrays: Array = []
	var vertices := PackedVector3Array()
	var world_vertices := PackedVector3Array()
	var dominant := PackedInt32Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var stride := 4
	var bind_to_bone: Array = []
	var bone_set: Dictionary = {}
	var fallback_bind := -1
	var mesh_xform := Transform3D.IDENTITY
	var pose_delta: Callable
	var center := Vector3.ZERO
	var axis := Vector3.UP

	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var distances := PackedFloat32Array()
	var above := PackedByteArray()
	var canonical := PackedInt32Array()
	var weld_lookup := {}

	var extended: Array = []
	var extended_dominant := PackedInt32Array()
	var world_override := {}
	var split_lookup := {}
	var split_world: Array[Vector3] = []
	var split_normal: Array[Vector3] = []
	var split_uv: Array[Vector2] = []
	var delta_cache := {}
	var edge_counts := {}
	## Edges that lie in the sever plane, the only real cap boundary.
	var plane_edges := {}
	var body_kept: Array[int] = []
	var body_indices := PackedInt32Array()
	## Ownership cut state: every whole triangle is the limb's or the body's, and
	## the seam edges are the gib edges only one gib triangle owns.
	var ownership := false
	var gib_edges := {}

	var gib_vertices := PackedVector3Array()
	var gib_normals := PackedVector3Array()
	var gib_uvs := PackedVector2Array()
	var gib_indices := PackedInt32Array()
	## The bridge triangles of an ownership cut: they belong to the limb, but
	## their surface is the garment, so the gib draws them as torn flesh.
	var gib_bridge_indices := PackedInt32Array()
	var gib_points := PackedVector3Array()
	var gib_min := Vector3(INF, INF, INF)
	var gib_max := Vector3(-INF, -INF, -INF)
	var gib_remap := {}
	var split_segments: Array[Vector2i] = []

	func prepare() -> bool:
		if world_vertices.is_empty() or dominant.size() != world_vertices.size():
			return false
		if stride != 4 and stride != 8:
			return false
		if axis.length_squared() < 0.000001:
			return false
		if bones.is_empty() or weights.is_empty():
			return false
		axis = axis.normalized()
		vertices = arrays[Mesh.ARRAY_VERTEX]
		if vertices.size() != world_vertices.size():
			return false
		if arrays[Mesh.ARRAY_INDEX] != null:
			indices = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			indices.resize(vertices.size())
			for i in vertices.size():
				indices[i] = i
		if indices.size() < 3 or indices.size() % 3 != 0:
			return false
		if arrays[Mesh.ARRAY_NORMAL] != null:
			normals = arrays[Mesh.ARRAY_NORMAL]
		if arrays[Mesh.ARRAY_TEX_UV] != null:
			uvs = arrays[Mesh.ARRAY_TEX_UV]
		var count := vertices.size()
		distances.resize(count)
		above.resize(count)
		canonical.resize(count)
		canonical.fill(-1)
		if not ownership:
			for i in count:
				var d := (world_vertices[i] - center).dot(axis)
				distances[i] = d
				above[i] = 1 if d > 0.0 else 0
		extended = arrays.duplicate(true)
		extended_dominant = dominant.duplicate()
		return true

	func run() -> void:
		# A plane cut is purely positional: everything above the plane leaves
		# with the gib, everything below stays on the body, and only the
		# crossing triangles split. An ownership cut keeps whole triangles:
		# the limb leaves whole and the triangles it blends with stay on the
		# body, which is the sleeve or trouser seam.
		for tri in range(0, indices.size() - 2, 3):
			var i0 := indices[tri]
			var i1 := indices[tri + 1]
			var i2 := indices[tri + 2]
			if i0 < 0 or i1 < 0 or i2 < 0:
				continue
			if i0 >= vertices.size() or i1 >= vertices.size() or i2 >= vertices.size():
				continue
			if ownership:
				var owned := (
					(1 if bone_set.has(dominant[i0]) else 0)
					+ (1 if bone_set.has(dominant[i1]) else 0)
					+ (1 if bone_set.has(dominant[i2]) else 0)
				)
				# A triangle with any corner on the severed limb leaves with
				# it. Those bridge triangles are what make the seam a closed
				# loop the cover is fitted to; kept on the body, their
				# limb-weighted corners sit on the limb and stretch across the
				# empty sleeve, and a stricter whole-corner rule leaves gaps in
				# the ring the bowl needs.
				if owned > 0:
					_emit_gib_tri(i0, i1, i2, owned < 3)
				else:
					_emit_body_tri(i0, i1, i2)
				continue
			var above_count := above[i0] + above[i1] + above[i2]
			if above_count == 0:
				_emit_body_tri(i0, i1, i2)
				continue
			if above_count == 3:
				_emit_gib_tri(i0, i1, i2, false)
				continue
			_split_triangle([i0, i1, i2])
		if ownership:
			# The seam is the boundary of the whole-triangle limb: an edge
			# only one gib triangle owns is where the limb tore off, and it is
			# the loop the cover has to fill.
			for key in gib_edges:
				if int(gib_edges[key]) == 1:
					plane_edges[key] = true

	func _split_triangle(triangle: Array[int]) -> void:
		var above_polygon: Array[int] = []
		var below_polygon: Array[int] = []
		var previous_split := -1
		for k in 3:
			var from_index: int = triangle[k]
			var to_index: int = triangle[(k + 1) % 3]
			var from_above := above[from_index] == 1
			var to_above := above[to_index] == 1
			if from_above:
				above_polygon.append(from_index)
			else:
				below_polygon.append(from_index)
			if from_above == to_above:
				continue
			var split_index := _split_point(from_index, to_index)
			above_polygon.append(split_index)
			below_polygon.append(split_index)
			if previous_split >= 0:
				split_segments.append(Vector2i(previous_split, split_index))
			previous_split = split_index
		var above_clean := _clean_polygon(above_polygon)
		var below_clean := _clean_polygon(below_polygon)
		# Only edges the cut itself creates are the real cap boundary. A
		# pre-existing seam (a duplicated neck ring between the head and the
		# body surfaces) also has both sides counted, and capping it builds
		# a collar marble instead of the flat cut lid.
		_record_plane_edges(above_clean)
		_record_plane_edges(below_clean)
		if above_clean.size() >= 3:
			_emit_gib(above_clean)
		if below_clean.size() >= 3:
			_emit_body(below_clean)

	## A corner exactly on the plane is visited twice, which would fan one
	## zero-area triangle; remove the consecutive duplicate.
	func _clean_polygon(polygon: Array[int]) -> Array[int]:
		var cleaned: Array[int] = []
		for index in polygon:
			if not cleaned.is_empty() and cleaned[cleaned.size() - 1] == index:
				continue
			cleaned.append(index)
		if cleaned.size() >= 2 and cleaned[0] == cleaned[cleaned.size() - 1]:
			cleaned.remove_at(cleaned.size() - 1)
		return cleaned

	func _emit_gib_tri(i0: int, i1: int, i2: int, bridge: bool = false) -> void:
		if ownership:
			var c0 := _canonical_of(i0)
			var c1 := _canonical_of(i1)
			var c2 := _canonical_of(i2)
			if c0 != c1:
				var k0 := GoreMath.edge_key(c0, c1)
				gib_edges[k0] = int(gib_edges.get(k0, 0)) + 1
			if c1 != c2:
				var k1 := GoreMath.edge_key(c1, c2)
				gib_edges[k1] = int(gib_edges.get(k1, 0)) + 1
			if c2 != c0:
				var k2 := GoreMath.edge_key(c2, c0)
				gib_edges[k2] = int(gib_edges.get(k2, 0)) + 1
		var m0 := _gib_vertex(i0)
		var m1 := _gib_vertex(i1)
		var m2 := _gib_vertex(i2)
		var first := gib_indices.size()
		gib_indices.append(m0)
		gib_indices.append(m1)
		gib_indices.append(m2)
		if bridge:
			gib_bridge_indices.append(m0)
			gib_bridge_indices.append(m1)
			gib_bridge_indices.append(m2)

	func _emit_body_tri(i0: int, i1: int, i2: int) -> void:
		body_kept.append(i0)
		body_kept.append(i1)
		body_kept.append(i2)
		body_indices.append(i0)
		body_indices.append(i1)
		body_indices.append(i2)

	func _emit_gib(polygon: Array[int], bridge: bool = false) -> void:
		# Split crossing polygons record edges as fallback if plane_edges is empty.
		_record_edges(polygon, true)
		if ownership:
			for k in polygon.size():
				var first := _canonical_of(int(polygon[k]))
				var second := _canonical_of(int(polygon[(k + 1) % polygon.size()]))
				if first == second:
					continue
				var key := GoreMath.edge_key(first, second)
				gib_edges[key] = int(gib_edges.get(key, 0)) + 1
		var mapped: Array[int] = []
		for index in polygon:
			mapped.append(_gib_vertex(index))
		if mapped.size() < 3:
			return
		var first := gib_indices.size()
		for i in range(1, mapped.size() - 1):
			gib_indices.append(mapped[0])
			gib_indices.append(mapped[i])
			gib_indices.append(mapped[i + 1])
		if bridge:
			for i in range(first, gib_indices.size()):
				gib_bridge_indices.append(gib_indices[i])

	## The body keeps whole triangles: a split polygon is fanned here exactly
	## like the gib side. Writing its four corners as indices would drop a
	## triangle and shift every following triangle in the surface.
	func _emit_body(polygon: Array[int]) -> void:
		_record_edges(polygon, false)
		for index in polygon:
			body_kept.append(index)
		for i in range(1, polygon.size() - 1):
			body_indices.append(polygon[0])
			body_indices.append(polygon[i])
			body_indices.append(polygon[i + 1])

	## Edge ownership is recorded on the canonical world positions, not on raw
	## indices: a UV seam would otherwise show an interior edge as a boundary.
	## Each side adds one to its own count, so a plane-cut edge is counted from
	## both sides and becomes a real cap boundary.
	func _record_edges(polygon: Array[int], gib_side: bool) -> void:
		for k in polygon.size():
			var first := _canonical_of(int(polygon[k]))
			var second := _canonical_of(int(polygon[(k + 1) % polygon.size()]))
			if first == second:
				continue
			var key := GoreMath.edge_key(first, second)
			var record: Array = edge_counts.get(key, [0, 0])
			record[0 if gib_side else 1] += 1
			edge_counts[key] = record

	## Lazy canonical vertex weld: only hashes vertices actually queried by
	## boundary/seam edges, skipping all untouched interior body vertices.
	func _canonical_of(index: int) -> int:
		if index >= 0 and index < canonical.size():
			var cached := canonical[index]
			if cached >= 0:
				return cached
			var key := GoreMath.position_key(world_vertices[index])
			if weld_lookup.has(key):
				cached = int(weld_lookup[key])
			else:
				weld_lookup[key] = index
				cached = index
			canonical[index] = cached
			return cached
		return index

	func _on_plane(index: int) -> bool:
		if index >= 0 and index < world_vertices.size():
			return absf(distances[index]) <= 0.000001
		# A split point is on the plane by construction.
		return true

	func _record_plane_edges(polygon: Array[int]) -> void:
		for k in polygon.size():
			var first := int(polygon[k])
			var second := int(polygon[(k + 1) % polygon.size()])
			if not _on_plane(first) or not _on_plane(second):
				continue
			var a := _canonical_of(first)
			var b := _canonical_of(second)
			if a == b:
				continue
			plane_edges[GoreMath.edge_key(a, b)] = true

	## One shared split point for both sides. `t` is the plane crossing of the
	## edge; the skin is the union of both endpoint influences, renormalised to
	## the surface's stride. A corner that already lies on the plane reuses its
	## original index, so the same physical point is never duplicated.
	func _split_point(edge_a: int, edge_b: int) -> int:
		var distance_a := distances[edge_a]
		var distance_b := distances[edge_b]
		var denominator := distance_a - distance_b
		var t := 0.5
		if absf(denominator) > 0.0000001:
			t = clampf(distance_a / denominator, 0.0, 1.0)
		var world_point := world_vertices[edge_a].lerp(world_vertices[edge_b], t)
		var key := GoreMath.position_key(world_point)
		if split_lookup.has(key):
			return int(split_lookup[key])
		if weld_lookup.has(key):
			var existing: int = int(weld_lookup[key])
			split_lookup[key] = existing
			return existing
		var skin := _combined_skin(edge_a, edge_b, t)
		if skin.is_empty():
			skin = _source_skin(edge_a)
		var retained := GoreCutCapBuilder.retarget_weights(
			stride, skin["bones"], skin["weights"], bind_to_bone, bone_set, fallback_bind
		)
		var world_normal := Vector3.UP
		var rest_normal := Vector3.UP
		if not normals.is_empty():
			world_normal = _world_normal(edge_a).lerp(_world_normal(edge_b), t).normalized()
			rest_normal = normals[edge_a].lerp(normals[edge_b], t).normalized()
		var uv := Vector2.ZERO
		if not uvs.is_empty() and edge_a < uvs.size() and edge_b < uvs.size():
			uv = uvs[edge_a].lerp(uvs[edge_b], t)
		var bind_custom := _custom0_lerp(edge_a, edge_b, t)
		# The retained side is solved through its blended skin, so the body mesh
		# and the skinned body cap both land exactly on the plane at the sever
		# pose. The exact world point travels in `world_override` for the gib
		# cap, which a single dominant-bone lookup could not reproduce.
		var rest_point := _blended_rest(world_point, retained, edge_a)
		var index := _append_extended(
			edge_a, rest_point, rest_normal, uv, skin["bones"], skin["weights"], bind_custom
		)
		split_world.append(world_point)
		split_normal.append(world_normal)
		split_uv.append(uv)
		split_lookup[key] = index
		world_override[index] = world_point
		return index

	func _world_of(index: int) -> Vector3:
		if index >= 0 and index < world_vertices.size():
			return world_vertices[index]
		var offset := index - world_vertices.size()
		if offset >= 0 and offset < split_world.size():
			return split_world[offset]
		return Vector3.ZERO

	func _world_normal(index: int) -> Vector3:
		if normals.is_empty() or index < 0 or index >= normals.size():
			return Vector3.UP
		return (_world_delta(dominant[index]).basis * normals[index]).normalized()

	## Pose in world space of one bone: the mesh transform times the skin
	## delta (pose times inverse bind). The bind space owns the mesh's unit
	## scale, so the dominant lookup and the skinned blend share it.
	func _world_delta(bone_idx: int) -> Transform3D:
		if delta_cache.has(bone_idx):
			return delta_cache[bone_idx]
		var affine := mesh_xform
		if bone_idx >= 0 and pose_delta.is_valid():
			affine = mesh_xform * (pose_delta.call(bone_idx) as Transform3D)
		delta_cache[bone_idx] = affine
		return affine

	func _gib_vertex(extended_index: int) -> int:
		if gib_remap.has(extended_index):
			return int(gib_remap[extended_index])
		var index := gib_vertices.size()
		gib_remap[extended_index] = index
		var world := _world_of(extended_index)
		var normal := Vector3.UP
		var uv := Vector2.ZERO
		if extended_index < world_vertices.size():
			normal = _world_normal(extended_index)
			if extended_index < uvs.size():
				uv = uvs[extended_index]
		else:
			var offset := extended_index - world_vertices.size()
			if offset >= 0 and offset < split_normal.size():
				normal = split_normal[offset]
			if offset >= 0 and offset < split_uv.size():
				uv = split_uv[offset]
		gib_vertices.append(world)
		gib_normals.append(normal)
		gib_uvs.append(uv)
		gib_points.append(world)
		gib_min = gib_min.min(world)
		gib_max = gib_max.max(world)
		return index

	func _source_skin(index: int) -> Dictionary:
		var out_bones := PackedInt32Array()
		var out_weights := PackedFloat32Array()
		out_bones.resize(stride)
		out_weights.resize(stride)
		for k in stride:
			var slot := index * stride + k
			out_bones[k] = bones[slot] if slot < bones.size() else 0
			out_weights[k] = weights[slot] if slot < weights.size() else 0.0
		return {"bones": out_bones, "weights": out_weights}

	func _combined_skin(edge_a: int, edge_b: int, t: float) -> Dictionary:
		var accumulated := {}
		for k in stride:
			var slot_a := edge_a * stride + k
			var slot_b := edge_b * stride + k
			if slot_a < weights.size() and weights[slot_a] > 0.0:
				var bind_a := bones[slot_a] if slot_a < bones.size() else -1
				accumulated[bind_a] = float(accumulated.get(bind_a, 0.0)) + weights[slot_a] * (1.0 - t)
			if slot_b < weights.size() and weights[slot_b] > 0.0:
				var bind_b := bones[slot_b] if slot_b < bones.size() else -1
				accumulated[bind_b] = float(accumulated.get(bind_b, 0.0)) + weights[slot_b] * t
		var entries: Array = []
		for bind_key in accumulated:
			var bind_idx := int(bind_key)
			if bind_idx < 0:
				continue
			if float(accumulated[bind_key]) < MIN_VERTEX_WEIGHT:
				continue
			entries.append([bind_idx, float(accumulated[bind_key])])
		if entries.is_empty():
			return {}
		entries.sort_custom(
			func(first: Array, second: Array) -> bool:
				return float(first[1]) > float(second[1])
		)
		var out_bones := PackedInt32Array()
		var out_weights := PackedFloat32Array()
		out_bones.resize(stride)
		out_weights.resize(stride)
		var total := 0.0
		for i in mini(entries.size(), stride):
			out_bones[i] = int(entries[i][0])
			out_weights[i] = float(entries[i][1])
			total += out_weights[i]
		if total <= 0.0:
			return {}
		for k in stride:
			out_weights[k] /= total
		return {"bones": out_bones, "weights": out_weights}

	## Inverse of the blended skin at the split point. Linear blend skinning
	## maps the rest point through the weighted sum of each bone's affine, so
	## inverting that sum is exact for the retained weights.
	func _blended_rest(world_point: Vector3, skin: Dictionary, fallback_index: int) -> Vector3:
		if skin.is_empty():
			return vertices[fallback_index]
		var skin_bones: PackedInt32Array = skin["bones"]
		var skin_weights: PackedFloat32Array = skin["weights"]
		# Basis has no addition operator, so the columns are accumulated and the
		# blended linear map is rebuilt from them.
		var column_x := Vector3.ZERO
		var column_y := Vector3.ZERO
		var column_z := Vector3.ZERO
		var origin := Vector3.ZERO
		var total := 0.0
		for k in stride:
			var weight := skin_weights[k]
			if weight <= 0.0:
				continue
			var bind_idx := skin_bones[k]
			var bone_idx := (
				int(bind_to_bone[bind_idx])
				if bind_idx >= 0 and bind_idx < bind_to_bone.size()
				else -1
			)
			var affine := _world_delta(bone_idx)
			column_x += affine.basis.x * weight
			column_y += affine.basis.y * weight
			column_z += affine.basis.z * weight
			origin += affine.origin * weight
			total += weight
		if total <= 0.000001:
			return vertices[fallback_index]
		var blended := Transform3D(Basis(column_x, column_y, column_z), origin)
		if absf(blended.basis.determinant()) < 0.000001:
			return vertices[fallback_index]
		return blended.affine_inverse() * world_point

	func _custom0_lerp(edge_a: int, edge_b: int, t: float) -> Vector3:
		var custom: Variant = arrays[Mesh.ARRAY_CUSTOM0]
		if custom is PackedFloat32Array:
			var packed := custom as PackedFloat32Array
			var a := edge_a * 4
			var b := edge_b * 4
			if a + 2 < packed.size() and b + 2 < packed.size():
				var from := Vector3(packed[a], packed[a + 1], packed[a + 2])
				var to := Vector3(packed[b], packed[b + 1], packed[b + 2])
				return from.lerp(to, t)
		if edge_a < vertices.size() and edge_b < vertices.size():
			return vertices[edge_a].lerp(vertices[edge_b], t)
		return Vector3.ZERO

	func _append_extended(
		source_index: int,
		rest_position: Vector3,
		rest_normal: Vector3,
		uv: Vector2,
		skin_bones: PackedInt32Array,
		skin_weights: PackedFloat32Array,
		bind_custom: Vector3
	) -> int:
		var index := (extended[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		for attr in range(Mesh.ARRAY_MAX):
			if attr == Mesh.ARRAY_INDEX:
				continue
			var values = extended[attr]
			if values == null:
				continue
			if attr == Mesh.ARRAY_VERTEX:
				values.append(rest_position)
			elif attr == Mesh.ARRAY_NORMAL:
				values.append(rest_normal)
			elif attr == Mesh.ARRAY_TEX_UV:
				values.append(uv)
			elif attr == Mesh.ARRAY_BONES:
				for k in stride:
					values.append(skin_bones[k])
			elif attr == Mesh.ARRAY_WEIGHTS:
				for k in stride:
					values.append(skin_weights[k])
			elif attr == Mesh.ARRAY_CUSTOM0:
				values.append(bind_custom.x)
				values.append(bind_custom.y)
				values.append(bind_custom.z)
				values.append(1.0)
			else:
				var components := GoreMeshSplitter.attribute_stride(attr)
				var base := source_index * components
				for k in components:
					values.append(values[base + k] if base + k < values.size() else 0)
			extended[attr] = values
		extended_dominant.append(dominant[source_index] if source_index < dominant.size() else -1)
		return index

	func _cut_loops() -> Array:
		if ownership:
			# An ownership cut has no plane crossings: the torn seam is the
			# boundary edge set, and it is what the cover is fitted to.
			var seam: Array[Vector2i] = []
			for key in plane_edges:
				seam.append(key as Vector2i)
			return _chain_loops(seam)
		return _chain_loops(split_segments)


	## Chains one edge set into closed loops, with every point taken from the
	## split surface's own world positions.
	func _chain_loops(edges: Array[Vector2i]) -> Array:
		var loops: Array = []
		if edges.is_empty():
			return loops
		var adjacency := {}
		var unused := {}
		for segment in edges:
			if segment.x == segment.y:
				continue
			if not adjacency.has(segment.x):
				adjacency[segment.x] = []
			if not adjacency.has(segment.y):
				adjacency[segment.y] = []
			adjacency[segment.x].append(segment.y)
			adjacency[segment.y].append(segment.x)
			unused[GoreMath.edge_key(segment.x, segment.y)] = true
		for segment in edges:
			var key := GoreMath.edge_key(segment.x, segment.y)
			if not unused.has(key):
				continue
			unused.erase(key)
			var loop: Array[int] = [segment.x, segment.y]
			var current := segment.y
			var guard := 0
			while guard < edges.size() + 2:
				guard += 1
				var following := -1
				for candidate in adjacency.get(current, []):
					var candidate_key := GoreMath.edge_key(current, candidate)
					if unused.has(candidate_key):
						unused.erase(candidate_key)
						following = int(candidate)
						break
				if following < 0:
					break
				if following == loop[0]:
					var points := PackedVector3Array()
					for index in loop:
						points.append(_world_of(index))
					loops.append({"points": points, "normal": axis})
					break
				loop.append(following)
				current = following
		return loops

	func result() -> Dictionary:
		if gib_indices.is_empty() or body_kept.is_empty():
			return {}
		var body_arrays: Variant = GoreMeshSplitter.subset_surface_arrays(
			extended, body_kept, body_indices, stride, bone_set, bind_to_bone, fallback_bind
		)
		if body_arrays == null:
			return {}
		# Only boundary vertices are queried by GoreCutCapBuilder, so restrict
		# source maps to endpoints referenced by plane_edges / edge_counts.
		var all_sources := {}
		var kept_sources := {}
		var boundary_verts := {}
		if not plane_edges.is_empty():
			for edge_key in plane_edges:
				var e := edge_key as Vector2i
				boundary_verts[e.x] = true
				boundary_verts[e.y] = true
		else:
			for edge_key in edge_counts:
				var e := edge_key as Vector2i
				boundary_verts[e.x] = true
				boundary_verts[e.y] = true
		var kept_flag := PackedByteArray()
		var extended_count := (extended[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		kept_flag.resize(extended_count)
		for idx in body_kept:
			if idx >= 0 and idx < extended_count:
				kept_flag[idx] = 1
		for idx_key in boundary_verts:
			var idx := int(idx_key)
			var pkey := GoreMath.position_key(_world_of(idx))
			all_sources[pkey] = idx
			if idx >= 0 and idx < extended_count and kept_flag[idx] == 1:
				kept_sources[pkey] = idx
		return {
			"gib": {
				"vertices": gib_vertices,
				"normals": gib_normals,
				"uvs": gib_uvs,
				"indices": gib_indices,
				"bridge_indices": gib_bridge_indices,
			},
			"body": body_arrays,
			"cap": {
				"edges": edge_counts,
				"plane_edges": plane_edges,
				"vertices": extended[Mesh.ARRAY_VERTEX],
				"dominant": extended_dominant,
				"bones": extended[Mesh.ARRAY_BONES],
				"weights": extended[Mesh.ARRAY_WEIGHTS],
				"bones_per_vertex": stride,
				"normals": extended[Mesh.ARRAY_NORMAL],
				"kept_sources": kept_sources,
				"all_sources": all_sources,
				"bone_set": bone_set,
				"bind_to_bone": bind_to_bone,
				"fallback_bind": fallback_bind,
				"world_override": world_override,
			},
			"gib_points": gib_points,
			"gib_min": gib_min,
			"gib_max": gib_max,
			"cut_loops": _cut_loops(),
		}


## Values per vertex in each attribute array. Tangent is 4, the four custom
## channels are 4 each; everything else is one element per vertex. Bones and
## weights use the surface's stride and are handled separately.
static func attribute_stride(attr: int) -> int:
	if attr == Mesh.ARRAY_TANGENT:
		return 4
	if attr >= Mesh.ARRAY_CUSTOM0 and attr <= Mesh.ARRAY_CUSTOM3:
		return 4
	return 1


## Rebuilds one surface from the body's own triangles: `kept_vertex_indices`
## lists every vertex the triangles still use and `kept_indices` is that
## triangle list in the extended arrays' index space. Every vertex that still
## carries an influence from the severed subtree is retargeted onto the bones
## that stayed: the severed weight is zeroed and the rest renormalised, and a
## vertex that was limb-only is pinned to the parent bind instead of
## collapsing to the origin.
static func subset_surface_arrays(
	arrays: Array,
	kept_vertex_indices: Array[int],
	kept_indices: PackedInt32Array,
	stride: int,
	bone_set: Dictionary,
	bind_to_bone: Array,
	fallback_bind: int
) -> Variant:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = (
		arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	)
	var uvs: PackedVector2Array = (
		arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	)
	var bones: PackedInt32Array = (
		arrays[Mesh.ARRAY_BONES] if arrays[Mesh.ARRAY_BONES] != null else PackedInt32Array()
	)
	var weights: PackedFloat32Array = (
		arrays[Mesh.ARRAY_WEIGHTS] if arrays[Mesh.ARRAY_WEIGHTS] != null else PackedFloat32Array()
	)
	var colors: PackedColorArray = (
		arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	)
	var tangents: PackedFloat32Array = (
		arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	)
	var custom0: PackedFloat32Array = (
		arrays[Mesh.ARRAY_CUSTOM0] if arrays[Mesh.ARRAY_CUSTOM0] != null else PackedFloat32Array()
	)
	var uv2s: PackedVector2Array = (
		arrays[Mesh.ARRAY_TEX_UV2] if arrays[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
	)

	var remap := PackedInt32Array()
	remap.resize(vertices.size())
	remap.fill(-1)
	var new_vertices := PackedVector3Array()
	var new_normals := PackedVector3Array()
	var new_uvs := PackedVector2Array()
	var new_bones := PackedInt32Array()
	var new_weights := PackedFloat32Array()
	var new_colors := PackedColorArray()
	var new_tangents := PackedFloat32Array()
	var new_uv2s := PackedVector2Array()
	var new_custom0 := PackedFloat32Array()

	for old_index in kept_vertex_indices:
		if old_index < 0 or old_index >= vertices.size() or remap[old_index] >= 0:
			continue
		remap[old_index] = new_vertices.size()
		new_vertices.append(vertices[old_index])
		if not normals.is_empty():
			new_normals.append(normals[old_index])
		if not uvs.is_empty():
			new_uvs.append(uvs[old_index])
		if not colors.is_empty():
			new_colors.append(colors[old_index])
		if not uv2s.is_empty():
			new_uv2s.append(uv2s[old_index])
		if not bones.is_empty() and not weights.is_empty():
			var old_start := old_index * stride
			for k in stride:
				var slot := old_start + k
				new_bones.append(bones[slot] if slot < bones.size() else 0)
				new_weights.append(weights[slot] if slot < weights.size() else 0.0)
		if not tangents.is_empty() and old_index * 4 + 3 < tangents.size():
			for k in 4:
				new_tangents.append(tangents[old_index * 4 + k])
		if not custom0.is_empty() and old_index * 4 + 3 < custom0.size():
			for k in 4:
				new_custom0.append(custom0[old_index * 4 + k])

	# A kept vertex can still carry a minor influence from the limb that left
	# (the triangle's dominant bone is a retained one, its other weights are
	# not). Zero those and renormalise onto the retained bones; if the vertex
	# was limb-only, pin it to the parent.
	if fallback_bind >= 0 and not new_bones.is_empty() and not new_weights.is_empty():
		for v in new_vertices.size():
			var start := v * stride
			var total := 0.0
			for k in stride:
				var slot := start + k
				var bind_idx: int = new_bones[slot]
				var bone_idx: int = (
					int(bind_to_bone[bind_idx])
					if bind_idx >= 0 and bind_idx < bind_to_bone.size()
					else -1
				)
				if bone_set.has(bone_idx):
					new_weights[slot] = 0.0
				else:
					total += new_weights[slot]
			if total <= 0.0001:
				for k in stride:
					new_weights[start + k] = 1.0 if k == 0 else 0.0
				new_bones[start] = fallback_bind
			else:
				for k in stride:
					new_weights[start + k] /= total

	var new_indices := PackedInt32Array()
	new_indices.resize(kept_indices.size())
	for i in kept_indices.size():
		var old_index := kept_indices[i]
		if old_index < 0 or old_index >= remap.size() or remap[old_index] < 0:
			return null
		new_indices[i] = remap[old_index]

	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = new_vertices
	out[Mesh.ARRAY_INDEX] = new_indices
	if not new_normals.is_empty():
		out[Mesh.ARRAY_NORMAL] = new_normals
	if not new_uvs.is_empty():
		out[Mesh.ARRAY_TEX_UV] = new_uvs
	if not new_colors.is_empty():
		out[Mesh.ARRAY_COLOR] = new_colors
	if not new_uv2s.is_empty():
		out[Mesh.ARRAY_TEX_UV2] = new_uv2s
	if not new_bones.is_empty() and not new_weights.is_empty():
		out[Mesh.ARRAY_BONES] = new_bones
		out[Mesh.ARRAY_WEIGHTS] = new_weights
	if not new_tangents.is_empty():
		out[Mesh.ARRAY_TANGENT] = new_tangents
	if not new_custom0.is_empty():
		out[Mesh.ARRAY_CUSTOM0] = new_custom0
	return out


## Fast body-only filter for the pre-built subcutaneous lining surface.
## Drops triangles owned by the severed bone subtree (or above the cut plane)
## without welding, cap generation, or rebuilding the lining from scratch.
static func filter_lining_surface(
	arrays: Array,
	world_vertices: PackedVector3Array,
	dominant: PackedInt32Array,
	stride: int,
	bind_to_bone: Array,
	bone_set: Dictionary,
	fallback_bind: int,
	cut_center: Vector3,
	cut_axis: Vector3,
	ownership: bool
) -> Variant:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = (
		arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	)
	if vertices.is_empty() or indices.size() < 3:
		return null
	var axis := cut_axis.normalized() if cut_axis.length_squared() > 0.000001 else Vector3.UP
	var kept_verts: Array[int] = []
	var kept_indices := PackedInt32Array()
	for tri in range(0, indices.size() - 2, 3):
		var i0 := indices[tri]
		var i1 := indices[tri + 1]
		var i2 := indices[tri + 2]
		if i0 < 0 or i1 < 0 or i2 < 0 or i0 >= vertices.size() or i1 >= vertices.size() or i2 >= vertices.size():
			continue
		if ownership:
			if bone_set.has(dominant[i0]) or bone_set.has(dominant[i1]) or bone_set.has(dominant[i2]):
				continue
		else:
			if (
				(world_vertices[i0] - cut_center).dot(axis) > 0.0
				or (world_vertices[i1] - cut_center).dot(axis) > 0.0
				or (world_vertices[i2] - cut_center).dot(axis) > 0.0
			):
				continue
		kept_verts.append(i0)
		kept_verts.append(i1)
		kept_verts.append(i2)
		kept_indices.append(i0)
		kept_indices.append(i1)
		kept_indices.append(i2)
	if kept_indices.is_empty():
		return null
	return subset_surface_arrays(
		arrays, kept_verts, kept_indices, stride, bone_set, bind_to_bone, fallback_bind
	)


## Plane cut of an extracted gib. That mesh is already in world metres and has
## no bone weights, so `split_surface` refuses it. `local_point` and
## `local_normal` are in the mesh's own space. Either side under 6 triangles
## returns an empty array and the caller keeps one piece.
static func split_unskinned(mesh: ArrayMesh, local_point: Vector3, local_normal: Vector3) -> Array:
	if mesh == null or local_normal.length_squared() < 0.000001:
		return []
	var normal := local_normal.normalized()
	var above := ArrayMesh.new()
	var below := ArrayMesh.new()
	var above_tris := 0
	var below_tris := 0
	for surface in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if verts.is_empty() or indices.size() < 3:
			continue
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var custom: PackedFloat32Array = (
			arrays[Mesh.ARRAY_CUSTOM0]
			if arrays[Mesh.ARRAY_CUSTOM0] is PackedFloat32Array
			else PackedFloat32Array()
		)
		var up := [PackedVector3Array(), PackedVector3Array(), PackedVector2Array(), PackedInt32Array(), PackedFloat32Array()]
		var dn := [PackedVector3Array(), PackedVector3Array(), PackedVector2Array(), PackedInt32Array(), PackedFloat32Array()]
		var up_map := {}
		var dn_map := {}
		var cursor := 0
		while cursor + 2 < indices.size():
			var ia := indices[cursor]
			var ib := indices[cursor + 1]
			var ic := indices[cursor + 2]
			cursor += 3
			var centroid := (verts[ia] + verts[ib] + verts[ic]) / 3.0
			var on_above := (centroid - local_point).dot(normal) >= 0.0
			var bucket: Array = up if on_above else dn
			var index_map: Dictionary = up_map if on_above else dn_map
			var out_v: PackedVector3Array = bucket[0]
			var out_n: PackedVector3Array = bucket[1]
			var out_uv: PackedVector2Array = bucket[2]
			var out_i: PackedInt32Array = bucket[3]
			var out_c: PackedFloat32Array = bucket[4]
			for corner in [ia, ib, ic]:
				if not index_map.has(corner):
					index_map[corner] = out_v.size()
					out_v.append(verts[corner])
					if corner < normals.size():
						out_n.append(normals[corner])
					if corner < uvs.size():
						out_uv.append(uvs[corner])
					if not custom.is_empty() and corner * 4 + 3 < custom.size():
						for k in 4:
							out_c.append(custom[corner * 4 + k])
				out_i.append(int(index_map[corner]))
			bucket[0] = out_v
			bucket[1] = out_n
			bucket[2] = out_uv
			bucket[3] = out_i
			bucket[4] = out_c
			if on_above:
				above_tris += 1
			else:
				below_tris += 1
		var material := mesh.surface_get_material(surface)
		_add_unskinned_surface(above, up[0], up[1], up[2], up[3], up[4], material)
		_add_unskinned_surface(below, dn[0], dn[1], dn[2], dn[3], dn[4], material)
	if above_tris < 6 or below_tris < 6:
		return []
	return [above, below]


static func _add_unskinned_surface(
	mesh: ArrayMesh,
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	custom: PackedFloat32Array,
	material: Material
) -> void:
	if indices.size() < 3:
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	if not normals.is_empty():
		arrays[Mesh.ARRAY_NORMAL] = normals
	if not uvs.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	var flags := 0
	if custom.size() == verts.size() * 4:
		arrays[Mesh.ARRAY_CUSTOM0] = custom
		flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	if material != null:
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)




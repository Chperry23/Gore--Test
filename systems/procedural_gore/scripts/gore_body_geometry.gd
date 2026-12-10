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
var _bind_to_bone: Array[int] = []
var _bone_to_bind: Dictionary = {}
## Cached bind-space outer surface points and outward normals bucketed by
## dominant bone index. Built once at rig init and refreshed only after a sever
## or reset so hit snapping never calls `surface_get_arrays()` during combat.
var _surface_bind_samples: Dictionary = {}
var _surface_bind_normals: Dictionary = {}
var _surface_cache_ready := false


func _init(dummy: GoreDummy) -> void:
	_dummy = dummy


func invalidate_surface_cache() -> void:
	_surface_cache_ready = false
	_surface_bind_samples.clear()
	_surface_bind_normals.clear()


func _ensure_bind_tables() -> bool:
	var mesh_instance := _dummy.mesh_instance
	var skeleton := _dummy.skeleton
	if mesh_instance == null or mesh_instance.skin == null or skeleton == null:
		return false
	if not _bind_to_bone.is_empty() and _bind_to_bone.size() == mesh_instance.skin.get_bind_count():
		return true
	var skin := mesh_instance.skin
	_bind_to_bone.clear()
	_bone_to_bind.clear()
	_bind_pose_by_bone.clear()
	for bind_idx in skin.get_bind_count():
		var mapped := skin.get_bind_bone(bind_idx)
		if mapped < 0:
			mapped = skeleton.find_bone(StringName(
				GorePoseSync.normalize_bone_name(String(skin.get_bind_name(bind_idx)))
			))
		_bind_to_bone.append(mapped)
		if mapped >= 0:
			_bind_pose_by_bone[mapped] = skin.get_bind_pose(bind_idx)
			_bone_to_bind[mapped] = bind_idx
	return true


## Precomputes per-bone bind-space surface samples from the current body mesh.
## Keeps hit snapping O(small bucket) with zero GPU readbacks on impact.
func rebuild_surface_cache() -> void:
	_surface_bind_samples.clear()
	_surface_bind_normals.clear()
	_surface_cache_ready = false
	var mesh_instance := _dummy.mesh_instance
	if mesh_instance == null or mesh_instance.mesh == null or not _ensure_bind_tables():
		return
	var raw_pts: Dictionary = {}
	var raw_norms: Dictionary = {}
	for surface_idx in mesh_instance.mesh.get_surface_count():
		var mat := mesh_instance.mesh.surface_get_material(surface_idx)
		if mat != null and mat.has_meta(&"gore_lining"):
			continue
		var arrays := mesh_instance.mesh.surface_get_arrays(surface_idx)
		var vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
		if not vertices is PackedVector3Array or (vertices as PackedVector3Array).is_empty():
			continue
		var verts := vertices as PackedVector3Array
		var norms: PackedVector3Array = (
			arrays[Mesh.ARRAY_NORMAL]
			if arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array
			else PackedVector3Array()
		)
		var bones: PackedInt32Array = (
			arrays[Mesh.ARRAY_BONES]
			if arrays[Mesh.ARRAY_BONES] is PackedInt32Array
			else PackedInt32Array()
		)
		var weights: PackedFloat32Array = (
			arrays[Mesh.ARRAY_WEIGHTS]
			if arrays[Mesh.ARRAY_WEIGHTS] is PackedFloat32Array
			else PackedFloat32Array()
		)
		var custom: PackedFloat32Array = (
			arrays[Mesh.ARRAY_CUSTOM0]
			if arrays[Mesh.ARRAY_CUSTOM0] is PackedFloat32Array
			else PackedFloat32Array()
		)
		var vcount := verts.size()
		var stride := maxi(1, bones.size() / vcount) if not bones.is_empty() else 4
		if not weights.is_empty():
			stride = mini(stride, maxi(1, weights.size() / vcount))
		var step := maxi(1, vcount / 1800)
		for vi in range(0, vcount, step):
			var best_w := -1.0
			var best_bind := -1
			for s in stride:
				var slot := vi * stride + s
				if slot >= weights.size() or slot >= bones.size():
					break
				if weights[slot] > best_w:
					best_w = weights[slot]
					best_bind = bones[slot]
			var bone_idx := (
				_bind_to_bone[best_bind]
				if best_bind >= 0 and best_bind < _bind_to_bone.size()
				else -1
			)
			if bone_idx < 0:
				continue
			var bpos := (
				Vector3(custom[vi * 4], custom[vi * 4 + 1], custom[vi * 4 + 2])
				if custom.size() >= (vi + 1) * 4
				else verts[vi]
			)
			var bnorm := norms[vi].normalized() if vi < norms.size() and norms[vi].length_squared() > 0.0001 else Vector3.FORWARD
			if not raw_pts.has(bone_idx):
				raw_pts[bone_idx] = []
				raw_norms[bone_idx] = []
			(raw_pts[bone_idx] as Array).append(bpos)
			(raw_norms[bone_idx] as Array).append(bnorm)

	for bone_key in raw_pts.keys():
		var pts_list: Array = raw_pts[bone_key]
		var nms_list: Array = raw_norms[bone_key]
		var compact_p := PackedVector3Array()
		var compact_n := PackedVector3Array()
		var stride_s := maxi(1, pts_list.size() / 140) if pts_list.size() > 140 else 1
		for i in range(0, pts_list.size(), stride_s):
			compact_p.append(pts_list[i])
			compact_n.append(nms_list[i])
		_surface_bind_samples[bone_key] = compact_p
		_surface_bind_normals[bone_key] = compact_n
	_surface_cache_ready = true


func surface_cache_sample_count() -> int:
	var total := 0
	for k in _surface_bind_samples.keys():
		total += (_surface_bind_samples[k] as PackedVector3Array).size()
	return total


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
	if mesh_instance == null or mesh_instance.skin == null or cut_frame.is_empty():
		return {}
	if not _ensure_bind_tables():
		return {}
	var bind_to_bone := _bind_to_bone
	var bone_to_bind := _bone_to_bind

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
		var surface_material := mesh_instance.mesh.surface_get_material(surface_idx)
		var is_lining_surface := surface_material != null and surface_material.has_meta(&"gore_lining")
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
		var need_world := (not is_lining_surface) or (not ownership)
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
			if need_world:
				world_vertices[vi] = (
					mesh_xform * (_bone_pose_delta(dominant[vi], pose_cache) * vertices[vi])
				)

		if is_lining_surface:
			# Filter the pre-built subcutaneous lining directly instead of
			# rebuilding all lining vertices from scratch after the cut.
			var carries_cut_bone := false
			if ownership:
				for bone_idx in dominant:
					if bone_set.has(bone_idx):
						carries_cut_bone = true
						break
				if not carries_cut_bone:
					body_mesh.add_surface_from_arrays(
						Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _surface_flags(arrays, bones_per_vertex)
					)
					body_mesh.surface_set_material(body_mesh.get_surface_count() - 1, surface_material)
					continue
			var lining_fallback := int(bone_to_bind.get(fallback_bone_idx, -1))
			var kept_lining: Variant = GoreMeshSplitter.filter_lining_surface(
				arrays,
				world_vertices,
				dominant,
				bones_per_vertex,
				bind_to_bone,
				bone_set,
				lining_fallback,
				cut_center,
				cut_axis,
				ownership
			)
			if kept_lining != null:
				body_mesh.add_surface_from_arrays(
					Mesh.PRIMITIVE_TRIANGLES,
					kept_lining,
					[],
					{},
					_surface_flags(kept_lining, bones_per_vertex)
				)
				body_mesh.surface_set_material(body_mesh.get_surface_count() - 1, surface_material)
			continue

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
	if lined.get_surface_count() == 0:
		return null
	return lined


## Clamp-safe outward-facing subcutaneous flesh shell. Welds vertices by
## position to average face normals smoothly, skips thin double-sided garment
## accessories (vest pouches, straps, collars where opposite faces cancel out),
## clamps inset against local triangle size, and preserves outward winding so
## the flesh wall never pokes outside intact clothing and lights naturally
## through bullet wounds.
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

	# Pass 1: Weld vertex positions on a 1 mm grid to compute smooth outward
	# normals, total incident area, and shortest incident edge per position.
	var weld_sum_normal: Dictionary = {}
	var weld_sum_area: Dictionary = {}
	var weld_min_edge: Dictionary = {}
	var weld_sum_centroid: Dictionary = {}
	var v_keys: Array[Vector3i] = []
	v_keys.resize(vertices.size())
	for vi in vertices.size():
		v_keys[vi] = GoreMath.position_key(vertices[vi])

	for i in range(0, source_indices.size() - 2, 3):
		var i0 := source_indices[i]
		var i1 := source_indices[i + 1]
		var i2 := source_indices[i + 2]
		if i0 < 0 or i1 < 0 or i2 < 0 or i0 >= vertices.size() or i1 >= vertices.size() or i2 >= vertices.size():
			continue
		var p0 := vertices[i0]
		var p1 := vertices[i1]
		var p2 := vertices[i2]
		var e0 := p1 - p0
		var e1 := p2 - p0
		# Godot front faces use clockwise winding, so outward normal is e1 x e0.
		var cross_n := e1.cross(e0)
		var area2 := cross_n.length()
		if area2 < 0.00000001:
			continue
		var l0 := e0.length()
		var l1 := e1.length()
		var l2 := (p2 - p1).length()
		var tri_min_edge := minf(l0, minf(l1, l2))
		for corner in [i0, i1, i2]:
			var k := v_keys[corner]
			weld_sum_normal[k] = (weld_sum_normal.get(k, Vector3.ZERO) as Vector3) + cross_n
			weld_sum_area[k] = float(weld_sum_area.get(k, 0.0)) + area2
			weld_sum_centroid[k] = (
				(weld_sum_centroid.get(k, Vector3.ZERO) as Vector3) + (p0 + p1 + p2) / 3.0 * area2
			)
			var prev_e := float(weld_min_edge.get(k, 999.0))
			if tri_min_edge < prev_e:
				weld_min_edge[k] = tri_min_edge

	# The garment's own faces at a scale where its millimetre triangles clear
	# the ray test's fixed epsilon: a corner is never inset more than half the
	# way to the far side of the garment, or it comes out of a thin lip or strap.
	var thickness_scale := 1.0
	var thickness_tree: TriangleMesh = null
	var span := 0.0
	for vi in vertices.size():
		span = maxf(span, absf(vertices[vi].y))
	if span > 0.0001:
		thickness_scale = 1000.0 / span
		var faces := PackedVector3Array()
		for i in range(0, source_indices.size() - 2, 3):
			for c in 3:
				var corner_index := source_indices[i + c]
				if corner_index < 0 or corner_index >= vertices.size():
					faces.resize(faces.size() - c)
					break
				faces.append(vertices[corner_index] * thickness_scale)
		thickness_tree = TriangleMesh.new()
		if faces.is_empty() or not thickness_tree.create_from_faces(faces):
			thickness_tree = null
	# Precompute clamped inset position and smooth outward normal per source vertex.
	var inset_pos := PackedVector3Array()
	var inset_norm := PackedVector3Array()
	var vertex_valid := PackedByteArray()
	inset_pos.resize(vertices.size())
	inset_norm.resize(vertices.size())
	vertex_valid.resize(vertices.size())
	for vi in vertices.size():
		var k := v_keys[vi]
		var area_sum := float(weld_sum_area.get(k, 0.0))
		if area_sum <= 0.00000001:
			vertex_valid[vi] = 0
			continue
		var sum_n: Vector3 = weld_sum_normal[k]
		var coherence := sum_n.length() / area_sum
		# Opposing faces on thin double-sided pockets/straps/collars cancel out
		# (`coherence < 0.22`), so exclude them while keeping torso/waist seam
		# vertices intact so the inner flesh lining stays solid without gaps.
		if coherence < 0.22:
			vertex_valid[vi] = 0
			continue
		var smooth_n := sum_n.normalized()
		# Also reject corners whose split normal fights the welded normal sharply.
		if normals[vi].length_squared() > 0.0001 and normals[vi].normalized().dot(smooth_n) < 0.15:
			vertex_valid[vi] = 0
			continue
		var local_min := float(weld_min_edge.get(k, inset * 4.0))
		var safe_inset := clampf(minf(inset, local_min * 0.45), 0.0018, inset)
		if thickness_tree != null:
			var origin := vertices[vi] * thickness_scale
			var hit := thickness_tree.intersect_ray(origin - smooth_n * 0.05, -smooth_n)
			if not hit.is_empty():
				var far := (hit["position"] as Vector3).distance_to(origin) / thickness_scale
				safe_inset = minf(safe_inset, far * 0.5)
		# The placed corner must still see its garment along the normal it
		# carries, or it stands outside the body at an open rim; the corner's
		# own split normal is the fallback, and a corner neither sees is dropped.
		var facing := smooth_n
		if thickness_tree != null:
			var facings: Array[Vector3] = [smooth_n]
			if normals[vi].length_squared() > 0.0001:
				facings.append(normals[vi].normalized())
			facing = Vector3.ZERO
			for candidate in facings:
				var placed := (vertices[vi] - candidate * safe_inset) * thickness_scale
				if not thickness_tree.intersect_ray(placed, candidate).is_empty():
					facing = candidate
					break
			if facing == Vector3.ZERO:
				vertex_valid[vi] = 0
				continue
		# A lining ray along `facing` would leave exactly through the garment's
		# vertex, where two triangles share an edge and an exact test can slip
		# between them; a fraction of a millimetre toward the faces it belongs to
		# puts the corner behind a face instead of behind that vertex.
		var toward: Vector3 = (weld_sum_centroid[k] as Vector3) / area_sum - vertices[vi]
		toward -= facing * toward.dot(facing)
		var shift := minf(0.0003, local_min * 0.1)
		if toward.length_squared() > 1e-12:
			toward = toward.normalized() * shift
		else:
			toward = Vector3.ZERO
		inset_pos[vi] = vertices[vi] + toward - facing * safe_inset
		inset_norm[vi] = facing
		vertex_valid[vi] = 1

	var out_vertices := PackedVector3Array()
	var out_normals := PackedVector3Array()
	var out_uvs := PackedVector2Array()
	var out_bones := PackedInt32Array()
	var out_weights := PackedFloat32Array()
	var out_indices := PackedInt32Array()
	var remap := PackedInt32Array()
	remap.resize(vertices.size())
	remap.fill(-1)
	var safe_scale := maxf(uv_scale, 0.0001)

	for i in range(0, source_indices.size() - 2, 3):
		var i0 := source_indices[i]
		var i1 := source_indices[i + 1]
		var i2 := source_indices[i + 2]
		if i0 < 0 or i1 < 0 or i2 < 0 or i0 >= vertices.size() or i1 >= vertices.size() or i2 >= vertices.size():
			continue
		if vertex_valid[i0] == 0 or vertex_valid[i1] == 0 or vertex_valid[i2] == 0:
			continue
		var orig_fn := (vertices[i2] - vertices[i0]).cross(vertices[i1] - vertices[i0])
		var new_p0 := inset_pos[i0]
		var new_p1 := inset_pos[i1]
		var new_p2 := inset_pos[i2]
		var new_fn := (new_p2 - new_p0).cross(new_p1 - new_p0)
		# Skip triangles that inverted or collapsed under insetting.
		if new_fn.length_squared() < 1e-12 or new_fn.dot(orig_fn) <= 0.0:
			continue
		for corner in [i0, i1, i2]:
			var mapped := remap[corner]
			if mapped < 0:
				mapped = out_vertices.size()
				remap[corner] = mapped
				var point := inset_pos[corner]
				out_vertices.append(point)
				out_normals.append(inset_norm[corner])
				out_uvs.append(
					Vector2(0.5, 0.5)
					+ Vector2(point.x + point.z * 0.37, point.y + point.z * 0.61) / safe_scale
				)
				for slot in bones_per_vertex:
					out_bones.append(bones[corner * bones_per_vertex + slot])
					out_weights.append(weights[corner * bones_per_vertex + slot])
			out_indices.append(mapped)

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


## Bind position and outward normal of the character surface vertex nearest
## `world_point`, looked up from the cached per-bone sample buckets with zero
## `surface_get_arrays()` calls during combat.
func snap_surface_wound(bone_idx: int, world_point: Vector3, world_normal: Vector3) -> Dictionary:
	var base := bind_wound(bone_idx, world_point, world_normal)
	if not _surface_cache_ready:
		rebuild_surface_cache()
	var skeleton := _dummy.skeleton
	if skeleton == null or bone_idx < 0:
		return base
	var delta := _bone_pose_delta(bone_idx, {})
	var best_pos: Vector3 = base["center"]
	var best_norm: Vector3 = base["forward"]
	var best_world: Vector3 = world_point
	var best_dist2 := 999.0
	var candidates: Array[int] = [bone_idx]
	var parent_idx := skeleton.get_bone_parent(bone_idx)
	if parent_idx >= 0:
		candidates.append(parent_idx)
	for child_idx in skeleton.get_bone_children(bone_idx):
		candidates.append(child_idx)
	var skel_xform := skeleton.global_transform
	for cand_bone in candidates:
		if not _surface_bind_samples.has(cand_bone):
			continue
		var pts: PackedVector3Array = _surface_bind_samples[cand_bone]
		var nms: PackedVector3Array = _surface_bind_normals[cand_bone]
		var cand_delta := _bone_pose_delta(cand_bone, {}) if cand_bone != bone_idx else delta
		var to_world := skel_xform * cand_delta
		for i in pts.size():
			var w := to_world * pts[i]
			var d2 := w.distance_squared_to(world_point)
			if d2 < best_dist2:
				best_dist2 = d2
				best_pos = pts[i]
				best_world = w
				if i < nms.size():
					best_norm = nms[i]
	# Blend snapped surface normal with bullet-hit normal so grazing hits still
	# orient cleanly onto the skin shell without going edge-on.
	var hit_forward: Vector3 = base["forward"]
	var blended := (best_norm * 0.65 + hit_forward * 0.35)
	if blended.length_squared() < 0.0001:
		blended = hit_forward
	return {
		"center": best_pos,
		"forward": blended.normalized(),
		"world_pos": best_world,
		"snapped": best_dist2 < 998.0,
	}


## Bind position of the shirt vertex nearest `world_point`. Uses the cached
## per-bone surface table so hit resolution avoids GPU array readbacks.
func nearest_surface_bind(bone_idx: int, world_point: Vector3) -> Vector3:
	return snap_surface_wound(bone_idx, world_point, Vector3.FORWARD)["center"]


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
		var vcount := (verts as PackedVector3Array).size()
		var bpv := 4
		var b_val: Variant = arrays[Mesh.ARRAY_BONES]
		if b_val is PackedInt32Array and vcount > 0:
			bpv = maxi(1, (b_val as PackedInt32Array).size() / vcount)
		cleaned.add_surface_from_arrays(
			Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, _surface_flags(arrays, bpv)
		)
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

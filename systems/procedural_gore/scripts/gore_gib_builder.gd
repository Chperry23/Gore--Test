class_name GoreGibBuilder
extends RefCounted

## Builds reusable, low-poly secondary chunk meshes once at startup. The
## pieces are deliberately small and irregular; the dummy gives each one a
## GoreGib rigid body, collision hull and landing/trail behavior.
##
## Meat chunks are generated from a displaced sphere. The hard pieces are the
## CC0 Wortmann skull/bone/heart meshes (see assets/bones and assets/organs for
## the credits) plus procedural lungs, rib and vertebra, normalized to gib sizes
## so the physics and material path stays the same as the procedural chunks.
##
## The mesh shaping is an independent implementation. AR3D Mesh Tools (MIT)
## and Godot-Destruction (MIT) informed the cut/inside-material and convex
## debris approach; neither addon is loaded or copied here.

const SKULL_PATH := "res://systems/procedural_gore/assets/bones/skull.obj"
const LONG_BONE_PATH := "res://systems/procedural_gore/assets/bones/long_bone.obj"
const HEART_PATH := "res://systems/procedural_gore/assets/organs/gib_001.obj"
## Imported meshes are authored at arbitrary scale; every gib is normalized to
## the longest edge here so a femur and a heart sit at human scale next to the
## 1.75 m character.
const SKULL_LENGTH := 0.215
# A real femur is ~0.45 m; the old 0.20 m normalization made every bone a
# pale cocktail stick next to the 1.75 m body.
const LONG_BONE_LENGTHS := [0.34, 0.27, 0.19]
const HEART_LENGTH := 0.135
const LUNG_LENGTH := 0.15
const RIB_LENGTH := 0.14
const VERTEBRA_LENGTH := 0.09

var _chunks: Array[Dictionary] = []
var _chips: Array[Dictionary] = []
var _long_bones: Array[Dictionary] = []
var _skull: Dictionary
var _heart: Dictionary
var _lungs: Dictionary
var _rib: Dictionary
var _vertebra: Dictionary
var _organs: Array[Dictionary] = []
var _ribcage: Dictionary = {}
var _spine_column: Dictionary = {}
var _viscera: Dictionary = {}
var _cranium: Dictionary = {}
var _bone_stub: Dictionary = {}
var _limb_shafts: Dictionary = {}


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7331
	for variant in 4:
		_chunks.append(_build_chunk(variant, rng))
	for variant in 3:
		_chips.append(_build_chip(variant, rng))
	for length in LONG_BONE_LENGTHS:
		var bone := _load_normalized(LONG_BONE_PATH, float(length))
		if not bone.is_empty():
			_long_bones.append(bone)
	var skull := _load_normalized(SKULL_PATH, SKULL_LENGTH)
	if not skull.is_empty():
		_skull = skull
	_heart = _load_normalized(HEART_PATH, HEART_LENGTH)
	if not _heart.is_empty():
		_organs.append(_heart)
	_lungs = _build_lungs()
	if not _lungs.is_empty():
		_organs.append(_lungs)
	_rib = _build_rib()
	_vertebra = _build_vertebra()
	if _long_bones.is_empty() or _organs.is_empty():
		push_warning("GoreGibBuilder: bone/heart meshes missing; using chips")


func build_chunk(rng: RandomNumberGenerator) -> Dictionary:
	if _chunks.is_empty():
		return {}
	return _chunks[rng.randi_range(0, _chunks.size() - 1)]


## Harness-only lookups: return an already built piece by fixed index without
## touching a random stream. The settle display uses these cached meshes so it
## adds no draw to the seeded gameplay path.
func cached_chunk(index: int = 0) -> Dictionary:
	if _chunks.is_empty():
		return {}
	return _chunks[index % _chunks.size()]


func cached_long_bone(index: int = 0) -> Dictionary:
	if _long_bones.is_empty():
		return {}
	return _long_bones[index % _long_bones.size()]


func build_bone_chip(rng: RandomNumberGenerator) -> Dictionary:
	if _chips.is_empty():
		return {}
	return _chips[rng.randi_range(0, _chips.size() - 1)]


func build_long_bone(rng: RandomNumberGenerator) -> Dictionary:
	if _long_bones.is_empty():
		return build_bone_chip(rng)
	return _long_bones[rng.randi_range(0, _long_bones.size() - 1)]


func build_skull() -> Dictionary:
	if not _skull.is_empty():
		return _skull
	if not _long_bones.is_empty():
		return _long_bones[0]
	return {}


func build_heart() -> Dictionary:
	return _heart


func build_lungs() -> Dictionary:
	return _lungs


func build_rib() -> Dictionary:
	return _rib


func build_vertebra() -> Dictionary:
	return _vertebra


## Articulated 5-pair ivory ribcage with central sternum for deep torso cavities.
func build_ribcage() -> Dictionary:
	if not _ribcage.is_empty():
		return _ribcage
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var pairs := 5
	var segs := 10
	var sides := 5
	for p in pairs:
		var t_pair := float(p) / float(pairs - 1)
		var y := lerpf(0.085, -0.075, t_pair)
		var rx := lerpf(0.082, 0.098, sin(t_pair * PI * 0.8 + 0.35))
		var rz := lerpf(0.068, 0.082, sin(t_pair * PI * 0.75 + 0.3))
		for side_sign in [-1.0, 1.0]:
			var base := vertices.size()
			for i in segs + 1:
				var u := float(i) / float(segs)
				var ang := lerpf(0.18, PI - 0.14, u)
				var center := Vector3(sin(ang) * rx * side_sign, y - u * 0.018, cos(ang) * rz)
				var outward := Vector3(sin(ang) * side_sign, 0.0, cos(ang)).normalized()
				var up_dir := Vector3.UP
				var r_rib := lerpf(0.0085, 0.0055, absf(u - 0.5) * 1.4)
				for j in sides:
					var a := TAU * float(j) / float(sides)
					vertices.append(center + outward * cos(a) * r_rib * 0.65 + up_dir * sin(a) * r_rib)
					uvs.append(Vector2(u, float(j) / float(sides)))
			for i in segs:
				for j in sides:
					var a := base + i * sides + j
					var b := base + i * sides + (j + 1) % sides
					var c := base + (i + 1) * sides + j
					var d := base + (i + 1) * sides + (j + 1) % sides
					if side_sign > 0.0:
						indices.append_array([a, b, c, b, d, c])
					else:
						indices.append_array([a, c, b, b, c, d])
	# Central sternum plate connecting the front ribs.
	_append_tapered_cylinder(vertices, uvs, indices, Vector3(0.0, 0.085, 0.074), Vector3(0.0, -0.045, 0.080), 0.018, 0.011, 6, 4)
	var normals := _compute_vertex_normals(vertices, indices)
	_ribcage = {"mesh": _mesh_from_arrays(vertices, normals, uvs, indices), "points": vertices}
	return _ribcage


## Segmented dorsal spine column seated inside the torso behind ribs/organs.
func build_spine_column() -> Dictionary:
	if not _spine_column.is_empty():
		return _spine_column
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for i in 7:
		var y := lerpf(-0.11, 0.11, float(i) / 6.0)
		_append_tapered_cylinder(
			vertices, uvs, indices,
			Vector3(0.0, y - 0.014, -0.055),
			Vector3(0.0, y + 0.014, -0.055),
			0.022, 0.020, 7, 2
		)
	var normals := _compute_vertex_normals(vertices, indices)
	_spine_column = {"mesh": _mesh_from_arrays(vertices, normals, uvs, indices), "points": vertices}
	return _spine_column


## Coiled abdominal viscera bundle for lower torso cavities.
func build_viscera_coils() -> Dictionary:
	if not _viscera.is_empty():
		return _viscera
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var steps := 36
	var sides := 6
	var base := vertices.size()
	for i in steps + 1:
		var t := float(i) / float(steps)
		var theta := t * TAU * 2.6
		var center := Vector3(
			sin(theta) * (0.048 + 0.014 * cos(theta * 0.5)),
			lerpf(-0.055, 0.045, t) + sin(theta * 2.0) * 0.012,
			cos(theta) * 0.036 + 0.024
		)
		var next_t := minf(1.0, t + 0.02)
		var next_theta := next_t * TAU * 2.6
		var next_c := Vector3(
			sin(next_theta) * (0.048 + 0.014 * cos(next_theta * 0.5)),
			lerpf(-0.055, 0.045, next_t) + sin(next_theta * 2.0) * 0.012,
			cos(next_theta) * 0.036 + 0.024
		)
		var tangent := (next_c - center).normalized()
		if tangent.length_squared() < 0.0001:
			tangent = Vector3.RIGHT
		var up_hint := Vector3.UP if absf(tangent.dot(Vector3.UP)) < 0.9 else Vector3.FORWARD
		var side_v := tangent.cross(up_hint).normalized()
		var up_v := tangent.cross(side_v).normalized()
		var radius := 0.017 + 0.004 * sin(t * 23.0)
		for j in sides:
			var a := TAU * float(j) / float(sides)
			vertices.append(center + side_v * cos(a) * radius + up_v * sin(a) * radius)
			uvs.append(Vector2(t * 4.0, float(j) / float(sides)))
	for i in steps:
		for j in sides:
			var a := base + i * sides + j
			var b := base + i * sides + (j + 1) % sides
			var c := base + (i + 1) * sides + j
			var d := base + (i + 1) * sides + (j + 1) % sides
			indices.append_array([a, b, c, b, d, c])
	var normals := _compute_vertex_normals(vertices, indices)
	_viscera = {"mesh": _mesh_from_arrays(vertices, normals, uvs, indices), "points": vertices}
	return _viscera


## Inner cranial skull dome revealed beneath deep head wounds.
func build_cranium_dome() -> Dictionary:
	if not _cranium.is_empty():
		return _cranium
	var sphere := SphereMesh.new()
	sphere.radius = 0.078
	sphere.height = 0.165
	sphere.radial_segments = 12
	sphere.rings = 8
	var arrays := sphere.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i in vertices.size():
		var p := vertices[i]
		p.z *= 1.08
		p.x *= 0.88
		if p.y < -0.02:
			p.x *= 0.82
		vertices[i] = p
	var normals := _compute_vertex_normals(vertices, indices)
	_cranium = {"mesh": _mesh_from_arrays(vertices, normals, uvs, indices), "points": vertices}
	return _cranium


## Anatomical limb bone shaft (single humerus/femur or paired radius/ulna or
## tibia/fibula) aligned along +Y from 0.0 to `length`.
func build_limb_bone_shaft(length: float, radius: float, paired: bool = false) -> Dictionary:
	var key := "%d_%d_%d" % [int(round(length * 1000.0)), int(round(radius * 1000.0)), 1 if paired else 0]
	if _limb_shafts.has(key):
		return _limb_shafts[key]
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var safe_len := maxf(length, 0.06)
	var safe_r := maxf(radius, 0.006)
	if paired:
		var spread := safe_r * 1.15
		_append_bone_shaft(vertices, uvs, indices, Vector3(-spread, 0.0, 0.0), safe_len, safe_r * 0.85)
		_append_bone_shaft(vertices, uvs, indices, Vector3(spread, 0.0, 0.004), safe_len * 0.96, safe_r * 0.72)
	else:
		_append_bone_shaft(vertices, uvs, indices, Vector3.ZERO, safe_len, safe_r)
	var normals := _compute_vertex_normals(vertices, indices)
	var built := {"mesh": _mesh_from_arrays(vertices, normals, uvs, indices), "points": vertices}
	_limb_shafts[key] = built
	return built


## Splintered protruding bone end aligned along +Y (length 1.0, radius 1.0) so
## stumps and detached limb cut faces scale it to each joint's radius.
func build_broken_bone_stub() -> Dictionary:
	if not _bone_stub.is_empty():
		return _bone_stub
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var sides := 8
	var rings := 4
	for r in rings + 1:
		var t := float(r) / float(rings)
		for j in sides:
			var a := TAU * float(j) / float(sides)
			var jagged := (0.18 * sin(a * 3.0 + 1.1) + 0.10 * cos(a * 5.0)) * t
			var rad := lerpf(1.05, 0.72, t) * (1.0 + 0.08 * sin(a * 2.0))
			vertices.append(Vector3(cos(a) * rad, t + jagged, sin(a) * rad))
			uvs.append(Vector2(float(j) / float(sides), t))
	for r in rings:
		for j in sides:
			var a := r * sides + j
			var b := r * sides + (j + 1) % sides
			var c := (r + 1) * sides + j
			var d := (r + 1) * sides + (j + 1) % sides
			indices.append_array([a, b, c, b, d, c])
	# Recessed dark marrow end cap at top.
	var tip_center := vertices.size()
	vertices.append(Vector3(0.0, 0.82, 0.0))
	uvs.append(Vector2(0.5, 0.5))
	var top_ring := rings * sides
	for j in sides:
		indices.append_array([top_ring + j, top_ring + (j + 1) % sides, tip_center])
	var normals := _compute_vertex_normals(vertices, indices)
	_bone_stub = {"mesh": _mesh_from_arrays(vertices, normals, uvs, indices), "points": vertices}
	return _bone_stub


func _append_bone_shaft(
	vertices: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	offset: Vector3,
	length: float,
	radius: float
) -> void:
	var rings := 6
	var sides := 7
	var base := vertices.size()
	for r in rings + 1:
		var t := float(r) / float(rings)
		# Flare ends slightly like anatomical epiphyses/condyles.
		var end_flare := 1.0 + 0.52 * pow(absf(t - 0.5) * 2.0, 2.4)
		var bend := sin(t * PI) * radius * 0.35
		for j in sides:
			var a := TAU * float(j) / float(sides)
			var rad := radius * end_flare * (1.0 + 0.08 * cos(a * 2.0))
			vertices.append(offset + Vector3(cos(a) * rad + bend, t * length, sin(a) * rad))
			uvs.append(Vector2(float(j) / float(sides), t))
	for r in rings:
		for j in sides:
			var a := base + r * sides + j
			var b := base + r * sides + (j + 1) % sides
			var c := base + (r + 1) * sides + j
			var d := base + (r + 1) * sides + (j + 1) % sides
			indices.append_array([a, b, c, b, d, c])


func _append_tapered_cylinder(
	vertices: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array,
	from_pt: Vector3,
	to_pt: Vector3,
	r_from: float,
	r_to: float,
	sides: int,
	rings: int
) -> void:
	var axis := to_pt - from_pt
	if axis.length_squared() < 0.000001:
		return
	var dir := axis.normalized()
	var hint := Vector3.RIGHT if absf(dir.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var side_v := dir.cross(hint).normalized()
	var up_v := side_v.cross(dir).normalized()
	var base := vertices.size()
	for r in rings + 1:
		var t := float(r) / float(rings)
		var center := from_pt.lerp(to_pt, t)
		var rad := lerpf(r_from, r_to, t)
		for j in sides:
			var a := TAU * float(j) / float(sides)
			vertices.append(center + side_v * cos(a) * rad + up_v * sin(a) * rad)
			uvs.append(Vector2(float(j) / float(sides), t))
	for r in rings:
		for j in sides:
			var a := base + r * sides + j
			var b := base + r * sides + (j + 1) % sides
			var c := base + (r + 1) * sides + j
			var d := base + (r + 1) * sides + (j + 1) % sides
			indices.append_array([a, b, c, b, d, c])


## A two-lobe lung mesh. The CC0 pack only supplied a heart and a leg-shaped
## mesh, so the lungs are built here as paired, tapered lobes rather than
## pretending an unrelated body part is an organ.
func _build_lungs() -> Dictionary:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 9
	sphere.rings = 6
	var arrays := sphere.surface_get_arrays(0)
	var source_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var source_uvs = arrays[Mesh.ARRAY_TEX_UV]
	var source_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for side in [-1, 1]:
		var start := vertices.size()
		var lobe_scale := Vector3(0.46, 0.92, 0.50)
		for i in source_vertices.size():
			var p := source_vertices[i] * lobe_scale
			p.x += 0.34 * float(side)
			# Pinch the medial face so the two lobes read as one organ rather
			# than two overlapping balls.
			p.z += 0.05 * (1.0 - absf(p.x))
			if side < 0 and p.y < -0.12:
				p.x = maxf(p.x, -0.11)
			vertices.append(p)
			if source_uvs is PackedVector2Array and (source_uvs as PackedVector2Array).size() == source_vertices.size():
				uvs.append((source_uvs as PackedVector2Array)[i])
			else:
				uvs.append(Vector2.ZERO)
		for idx in source_indices:
			indices.append(start + idx)
	return _finish_organic(vertices, uvs, indices, LUNG_LENGTH)


## A short curved rib section. Generated rather than imported because the CC0
## pack has no rib mesh; the arc and tapered ends keep it distinct from the
## long bones and chips.
func _build_rib() -> Dictionary:
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var segments := 12
	var sides := 6
	for i in segments + 1:
		var t := float(i) / float(segments)
		var angle := lerpf(-1.22, 1.22, t)
		var center := Vector3(sin(angle) * 0.62, cos(angle) * 0.62, 0.0)
		var radial := Vector3(sin(angle), cos(angle), 0.0).normalized()
		var depth := Vector3.FORWARD
		var radius := 0.034 * (1.0 - 0.45 * absf(t - 0.5) * 2.0)
		for j in sides:
			var a := TAU * float(j) / float(sides)
			vertices.append(center + radial * cos(a) * radius + depth * sin(a) * radius)
			uvs.append(Vector2(t, float(j) / float(sides)))
	for i in segments:
		for j in sides:
			var a := i * sides + j
			var b := i * sides + (j + 1) % sides
			var c := (i + 1) * sides + j
			var d := (i + 1) * sides + (j + 1) % sides
			indices.append_array([a, b, c, b, d, c])
	return _finish_organic(vertices, uvs, indices, RIB_LENGTH)


## A flattened low-poly ring with a central hole, the silhouette of a vertebra
## without claiming a scanned anatomical mesh.
func _build_vertebra() -> Dictionary:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.24
	torus.outer_radius = 0.52
	torus.rings = 8
	torus.ring_segments = 10
	var arrays := torus.surface_get_arrays(0)
	var source_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var source_uvs = arrays[Mesh.ARRAY_TEX_UV]
	var source_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	for i in source_vertices.size():
		vertices.append(source_vertices[i] * Vector3(1.0, 0.68, 0.58))
		if source_uvs is PackedVector2Array and (source_uvs as PackedVector2Array).size() == source_vertices.size():
			uvs.append((source_uvs as PackedVector2Array)[i])
		else:
			uvs.append(Vector2.ZERO)
	return _finish_organic(vertices, uvs, source_indices, VERTEBRA_LENGTH)


func _finish_organic(
	vertices: PackedVector3Array, uvs: PackedVector2Array, indices: PackedInt32Array, target_length: float
) -> Dictionary:
	if vertices.is_empty():
		return {}
	var aabb := AABB(vertices[0], Vector3.ZERO)
	for p in vertices:
		aabb = aabb.expand(p)
	var longest := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	if longest <= 0.0001:
		return {}
	var scale := target_length / longest
	var center := aabb.get_center()
	var points := PackedVector3Array()
	for i in vertices.size():
		vertices[i] = (vertices[i] - center) * scale
		points.append(vertices[i])
	var normals := _compute_vertex_normals(vertices, indices)
	return {"mesh": _mesh_from_arrays(vertices, normals, uvs, indices), "points": points}


func _build_chunk(variant: int, rng: RandomNumberGenerator) -> Dictionary:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 7
	sphere.rings = 4
	var arrays := sphere.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var points := PackedVector3Array()
	# `size` is the chunk radius in metres before the lobe and stretch: a
	# palm-sized hunk of meat is the right scale for secondary debris next
	# to a 1.75 m character, while a 9-19 cm rock reads as a boulder.
	var size := 0.020 + float(variant) * 0.003
	var stretch := Vector3(
		1.0 + float(variant) * 0.11,
		0.78 - float(variant) * 0.045,
		1.12 + float(variant) * 0.07
	)

	for i in vertices.size():
		var p := vertices[i]
		var lobe := 1.0 + sin(p.x * 5.7 + float(variant) * 1.9) * 0.18
		lobe += cos(p.z * 7.1 - float(variant) * 2.3) * 0.12
		p *= lobe * size * stretch
		p += Vector3(
			rng.randf_range(-0.012, 0.012),
			rng.randf_range(-0.012, 0.012),
			rng.randf_range(-0.012, 0.012)
		) * size
		vertices[i] = p
		points.append(p)

	# The sphere's original normals no longer describe the displaced surface.
	# Area-weighted vertex normals restore lighting on the lobes and stretch.
	var normals := _compute_vertex_normals(vertices, indices)
	var mesh := _mesh_from_arrays(vertices, normals, uvs, indices)
	return {"mesh": mesh, "points": points}


## A splinter of bone: an irregular, tapered box, small enough to read as a
## chip next to the imported femur and skull.
func _build_chip(variant: int, rng: RandomNumberGenerator) -> Dictionary:
	var box := BoxMesh.new()
	box.size = Vector3(0.082, 0.021, 0.030)
	var arrays := box.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var points := PackedVector3Array()
	for i in vertices.size():
		var p := vertices[i]
		var taper := 1.0 - float(variant) * 0.18
		p.x *= taper + p.x * 1.4
		p.z *= 0.7 + 0.5 * absf(p.y) / 0.011
		p += Vector3(
			rng.randf_range(-0.006, 0.006),
			rng.randf_range(-0.003, 0.003),
			rng.randf_range(-0.004, 0.004)
		)
		vertices[i] = p
		points.append(p)
	var normals := _compute_vertex_normals(vertices, indices)
	return {"mesh": _mesh_from_arrays(vertices, normals, uvs, indices), "points": points}


## Loads an imported mesh, merges it to a single centred surface and scales its
## longest edge to `target_length`. The result is a normal gib mesh with the
## same convex-hull input as a procedural chunk.
func _load_normalized(path: String, target_length: float) -> Dictionary:
	var source := load(path) as Mesh
	if source == null or source.get_surface_count() == 0:
		return {}
	var arrays := source.surface_get_arrays(0)
	if arrays.is_empty():
		return {}
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var uv_value = arrays[Mesh.ARRAY_TEX_UV]
	var uvs: PackedVector2Array = uv_value if uv_value is PackedVector2Array else PackedVector2Array()
	var aabb := source.get_aabb()
	var longest := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	if longest <= 0.0001:
		return {}
	var scale := target_length / longest
	var center := aabb.get_center()
	var points := PackedVector3Array()
	for i in vertices.size():
		var p := (vertices[i] - center) * scale
		vertices[i] = p
		points.append(p)
	if indices.is_empty():
		for i in vertices.size():
			indices.append(i)
	var normals: PackedVector3Array
	var normal_value = arrays[Mesh.ARRAY_NORMAL]
	if normal_value is PackedVector3Array and (normal_value as PackedVector3Array).size() == vertices.size():
		normals = normal_value
	else:
		normals = _compute_vertex_normals(vertices, indices)
	var mesh := _mesh_from_arrays(vertices, normals, uvs, indices)
	return {"mesh": mesh, "points": points}


func _compute_vertex_normals(
	vertices: PackedVector3Array, indices: PackedInt32Array
) -> PackedVector3Array:
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	for i in range(0, indices.size() - 2, 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		if a >= vertices.size() or b >= vertices.size() or c >= vertices.size():
			continue
		# Godot front-facing triangles use CW winding, so (c-a)x(b-a) points outward.
		var face := (vertices[c] - vertices[a]).cross(vertices[b] - vertices[a])
		normals[a] = normals[a] + face
		normals[b] = normals[b] + face
		normals[c] = normals[c] + face
	for i in normals.size():
		normals[i] = normals[i].normalized() if normals[i].length_squared() > 0.000001 else Vector3.UP
	return normals


func _mesh_from_arrays(
	vertices: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	indices: PackedInt32Array
) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

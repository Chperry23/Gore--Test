class_name VisceralAnatomyMeshes
extends RefCounted

## Procedural 3D anatomical mesh factory for Visceral Gore v2.
## Every triangle is mathematically checked against Godot 4's CW front-face
## winding (`(c - a).cross(b - a)` points outward) so normals and lighting
## are 100% consistent with zero inverted surfaces.

static var _cache: Dictionary = {}


static func _push_tri(
	verts: PackedVector3Array,
	idx: PackedInt32Array,
	a: int,
	b: int,
	c: int,
	ref_center: Vector3
) -> void:
	var va := verts[a]
	var vb := verts[b]
	var vc := verts[c]
	var face_n := (vc - va).cross(vb - va)
	var mid := (va + vb + vc) * (1.0 / 3.0)
	if face_n.dot(mid - ref_center) >= 0.0:
		idx.append(a); idx.append(b); idx.append(c)
	else:
		idx.append(a); idx.append(c); idx.append(b)


static func _finalize(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	idx: PackedInt32Array,
	custom0: PackedFloat32Array = PackedFloat32Array()
) -> ArrayMesh:
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var flags := 0
	if not custom0.is_empty():
		arr[Mesh.ARRAY_CUSTOM0] = custom0
		flags = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, flags)
	return mesh


static func _add_ellipsoid(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	idx: PackedInt32Array,
	center: Vector3,
	radii: Vector3,
	rot: Basis = Basis.IDENTITY,
	rings: int = 8,
	segs: int = 12,
	noise_amp: float = 0.0,
	seed_val: float = 1.0
) -> void:
	var base := verts.size()
	for r in rings + 1:
		var v := float(r) / float(rings)
		var phi := v * PI
		var sp := sin(phi)
		var cp := cos(phi)
		for s in segs + 1:
			var u := float(s) / float(segs)
			var th := u * TAU
			var unit := Vector3(sp * cos(th), cp, sp * sin(th))
			var bump := 1.0
			if noise_amp > 0.0:
				bump += noise_amp * (
					sin(unit.x * 5.2 + seed_val * 2.1) * cos(unit.y * 4.7 - seed_val) * 0.6
					+ sin(unit.z * 7.3 + unit.x * 3.9 + seed_val * 3.7) * 0.4
				)
			var lp := Vector3(unit.x * radii.x, unit.y * radii.y, unit.z * radii.z) * bump
			var ln := Vector3(
				unit.x / maxf(radii.x, 0.001),
				unit.y / maxf(radii.y, 0.001),
				unit.z / maxf(radii.z, 0.001)
			).normalized()
			verts.append(center + rot * lp)
			norms.append((rot * ln).normalized())
			uvs.append(Vector2(u, v))
	var stride := segs + 1
	for r in rings:
		for s in segs:
			var a := base + r * stride + s
			var b := a + 1
			var c := a + stride
			var d := c + 1
			_push_tri(verts, idx, a, c, b, center)
			_push_tri(verts, idx, b, c, d, center)


static func _add_tube(
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	uvs: PackedVector2Array,
	idx: PackedInt32Array,
	pts: Array[Vector3],
	rads: Array[float],
	sides: int = 8,
	cap_ends: bool = true
) -> void:
	if pts.size() < 2:
		return
	var base := verts.size()
	var prev_n := Vector3.UP
	for i in pts.size():
		var tan_v: Vector3
		if i == 0:
			tan_v = (pts[1] - pts[0]).normalized()
		elif i == pts.size() - 1:
			tan_v = (pts[i] - pts[i - 1]).normalized()
		else:
			tan_v = (pts[i + 1] - pts[i - 1]).normalized()
		if tan_v.length_squared() < 0.00001:
			tan_v = Vector3.UP
		var n := prev_n - tan_v * prev_n.dot(tan_v)
		if n.length_squared() < 0.0001:
			n = tan_v.cross(Vector3.RIGHT if absf(tan_v.x) < 0.8 else Vector3.FORWARD)
		n = n.normalized()
		prev_n = n
		var b := tan_v.cross(n).normalized()
		var rad := rads[mini(i, rads.size() - 1)]
		var v_coord := float(i) / float(maxi(pts.size() - 1, 1))
		for s in sides + 1:
			var ang := TAU * float(s) / float(sides)
			var radial := n * cos(ang) + b * sin(ang)
			verts.append(pts[i] + radial * rad)
			norms.append(radial)
			uvs.append(Vector2(float(s) / float(sides), v_coord))
	var stride := sides + 1
	for i in pts.size() - 1:
		var seg_mid := (pts[i] + pts[i + 1]) * 0.5
		for s in sides:
			var a := base + i * stride + s
			var b := a + 1
			var c := a + stride
			var d := c + 1
			_push_tri(verts, idx, a, b, c, seg_mid)
			_push_tri(verts, idx, b, d, c, seg_mid)
	if cap_ends:
		var t0 := (pts[0] - pts[1]).normalized()
		var c0 := verts.size()
		verts.append(pts[0]); norms.append(t0); uvs.append(Vector2(0.5, 0.5))
		for s in sides:
			_push_tri(verts, idx, c0, base + s, base + s + 1, pts[1])
		var last := pts.size() - 1
		var t1 := (pts[last] - pts[last - 1]).normalized()
		var c1 := verts.size()
		verts.append(pts[last]); norms.append(t1); uvs.append(Vector2(0.5, 0.5))
		var row := base + last * stride
		for s in sides:
			_push_tri(verts, idx, c1, row + s, row + s + 1, pts[last - 1])


## Sculpted 3D ribcage (5 pairs of curved ribs + central sternum).
static func ribcage() -> ArrayMesh:
	if _cache.has("ribcage"):
		return _cache["ribcage"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	# Sternum plate in front.
	var stern_pts: Array[Vector3] = [
		Vector3(0.0, 0.088, 0.070),
		Vector3(0.0, 0.045, 0.086),
		Vector3(0.0, -0.015, 0.088),
		Vector3(0.0, -0.068, 0.078),
	]
	_add_tube(v, n, uv, idx, stern_pts, [0.012, 0.011, 0.010, 0.008], 8, true)
	# 7 bilateral arched ribs wrapping from dorsal spine to front sternum.
	for row in 7:
		var t := float(row) / 6.0
		var y_back := lerpf(0.086, -0.080, t)
		var y_front := y_back - 0.022
		var rx := lerpf(0.084, 0.118, sin(t * PI * 0.72 + 0.35))
		var rz := lerpf(0.072, 0.092, sin(t * PI * 0.72 + 0.35))
		for side_val in [-1.0, 1.0]:
			var side: float = float(side_val)
			var pts: Array[Vector3] = []
			var rads: Array[float] = []
			for step in 9:
				var u := float(step) / 8.0
				var ang := lerpf(-0.18, PI * 0.88, u)
				var px := side * sin(ang) * rx
				var pz := -cos(ang) * rz
				var py := lerpf(y_back, y_front, u) - sin(u * PI) * 0.008
				pts.append(Vector3(px, py, pz))
				rads.append(0.0074 if (step > 0 and step < 8) else 0.0056)
			_add_tube(v, n, uv, idx, pts, rads, 6, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache["ribcage"] = mesh
	return mesh


## Single detached curved rib bone for evisceration / blasts.
static func single_rib() -> ArrayMesh:
	if _cache.has("single_rib"):
		return _cache["single_rib"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	for i in 10:
		var u := float(i) / 9.0
		var ang := lerpf(-0.9, 1.25, u)
		pts.append(Vector3(cos(ang) * 0.095 - 0.04, sin(u * PI) * 0.016, sin(ang) * 0.080))
		rads.append(0.0088 if (i > 0 and i < 9) else 0.0055)
	_add_tube(v, n, uv, idx, pts, rads, 6, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache["single_rib"] = mesh
	return mesh


## Vertebral spine column seated dorsally inside the torso.
static func spine_column() -> ArrayMesh:
	if _cache.has("spine_column"):
		return _cache["spine_column"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	for i in 8:
		var y := lerpf(-0.15, 0.14, float(i) / 7.0)
		var z := -0.056 + sin(float(i) * 0.55) * 0.006
		_add_ellipsoid(v, n, uv, idx, Vector3(0.0, y, z), Vector3(0.023, 0.017, 0.021), Basis.IDENTITY, 6, 8)
		_add_ellipsoid(v, n, uv, idx, Vector3(0.0, y - 0.005, z - 0.024), Vector3(0.008, 0.011, 0.014), Basis.IDENTITY, 4, 6)
	var mesh := _finalize(v, n, uv, idx)
	_cache["spine_column"] = mesh
	return mesh


## Single detached vertebra bone.
static func vertebra() -> ArrayMesh:
	if _cache.has("vertebra"):
		return _cache["vertebra"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	_add_ellipsoid(v, n, uv, idx, Vector3.ZERO, Vector3(0.026, 0.018, 0.024), Basis.IDENTITY, 7, 10, 0.08, 3.0)
	_add_ellipsoid(v, n, uv, idx, Vector3(0.0, -0.004, -0.026), Vector3(0.009, 0.012, 0.016), Basis.IDENTITY, 5, 6)
	_add_ellipsoid(v, n, uv, idx, Vector3(0.026, 0.0, -0.008), Vector3(0.014, 0.008, 0.008), Basis.IDENTITY, 4, 6)
	_add_ellipsoid(v, n, uv, idx, Vector3(-0.026, 0.0, -0.008), Vector3(0.014, 0.008, 0.008), Basis.IDENTITY, 4, 6)
	var mesh := _finalize(v, n, uv, idx)
	_cache["vertebra"] = mesh
	return mesh


## Sculpted anatomical heart with asymmetric apex and aortic arch stubs.
static func heart() -> ArrayMesh:
	if _cache.has("heart"):
		return _cache["heart"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var tilt := Basis.from_euler(Vector3(0.18, 0.12, -0.30))
	_add_ellipsoid(v, n, uv, idx, Vector3(0.0, -0.004, 0.0), Vector3(0.044, 0.056, 0.040), tilt, 10, 14, 0.10, 1.7)
	_add_ellipsoid(v, n, uv, idx, Vector3(0.020, 0.024, -0.006), Vector3(0.026, 0.028, 0.024), Basis.IDENTITY, 7, 10, 0.08, 4.1)
	# Aorta arch + pulmonary trunk.
	_add_tube(v, n, uv, idx, [
		Vector3(0.004, 0.036, -0.002),
		Vector3(0.002, 0.068, 0.004),
		Vector3(-0.016, 0.074, -0.012),
	], [0.012, 0.011, 0.009], 7, true)
	_add_tube(v, n, uv, idx, [
		Vector3(-0.014, 0.030, 0.014),
		Vector3(-0.024, 0.056, 0.016),
	], [0.010, 0.008], 6, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache["heart"] = mesh
	return mesh


## Single contoured lung lobe (side = -1 right lung, +1 left lung).
static func lung(side: float = 1.0) -> ArrayMesh:
	var key := "lung_L" if side >= 0.0 else "lung_R"
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var tilt := Basis.from_euler(Vector3(0.08, 0.0, side * -0.14))
	_add_ellipsoid(v, n, uv, idx, Vector3(0.0, 0.010, 0.0), Vector3(0.040, 0.072, 0.046), tilt, 9, 12, 0.10, 2.3 + side)
	_add_ellipsoid(v, n, uv, idx, Vector3(side * 0.008, -0.034, 0.008), Vector3(0.044, 0.044, 0.048), Basis.IDENTITY, 8, 12, 0.09, 5.1 + side)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Wedge-shaped anatomical liver.
static func liver() -> ArrayMesh:
	if _cache.has("liver"):
		return _cache["liver"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var rot := Basis.from_euler(Vector3(0.12, -0.22, 0.28))
	_add_ellipsoid(v, n, uv, idx, Vector3(-0.016, 0.0, 0.0), Vector3(0.056, 0.036, 0.040), rot, 9, 12, 0.11, 7.2)
	_add_ellipsoid(v, n, uv, idx, Vector3(0.032, 0.008, 0.008), Vector3(0.034, 0.022, 0.028), rot, 7, 10, 0.08, 9.4)
	var mesh := _finalize(v, n, uv, idx)
	_cache["liver"] = mesh
	return mesh


## Dense multi-coil glistening intestinal cluster for belly cavity & spilled guts.
static func viscera_mass() -> ArrayMesh:
	if _cache.has("viscera_mass"):
		return _cache["viscera_mass"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	for i in 30:
		var t := float(i) / 29.0
		var a := t * TAU * 2.85
		var y := lerpf(-0.052, 0.052, t) + sin(a * 1.9) * 0.012
		var x := sin(a) * lerpf(0.052, 0.072, sin(t * PI))
		var z := cos(a * 1.35) * 0.044 + sin(a * 0.7) * 0.016
		pts.append(Vector3(x, y, z))
		rads.append(0.0165 + sin(t * 24.0) * 0.0028)
	_add_tube(v, n, uv, idx, pts, rads, 8, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache["viscera_mass"] = mesh
	return mesh


## Single glossy intestinal link for dangling physics gut rope chains.
static func intestine_link(length: float = 0.095, radius: float = 0.017) -> ArrayMesh:
	var key := "gut_link_%.3f_%.3f" % [length, radius]
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	for i in 7:
		var t := float(i) / 6.0
		var y := (t - 0.5) * length
		var sway := sin(t * PI) * radius * 0.55
		pts.append(Vector3(sway, y, cos(t * PI * 2.0) * radius * 0.25))
		rads.append(radius * (0.82 + 0.26 * sin(t * PI * 3.0)))
	_add_tube(v, n, uv, idx, pts, rads, 8, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Sculpted skull cranium + brow + maxilla seated inside Guard Head bone bounds.
static func cranium() -> ArrayMesh:
	if _cache.has("cranium"):
		return _cache["cranium"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	_add_ellipsoid(v, n, uv, idx, Vector3(0.0, 0.014, -0.006), Vector3(0.072, 0.082, 0.086), Basis.IDENTITY, 10, 14, 0.04, 1.3)
	_add_ellipsoid(v, n, uv, idx, Vector3(0.0, -0.040, 0.036), Vector3(0.048, 0.038, 0.044), Basis.IDENTITY, 8, 12, 0.06, 2.7)
	# Zygomatic cheeks.
	_add_ellipsoid(v, n, uv, idx, Vector3(0.048, -0.016, 0.028), Vector3(0.018, 0.022, 0.024), Basis.IDENTITY, 6, 8)
	_add_ellipsoid(v, n, uv, idx, Vector3(-0.048, -0.016, 0.028), Vector3(0.018, 0.022, 0.024), Basis.IDENTITY, 6, 8)
	var mesh := _finalize(v, n, uv, idx)
	_cache["cranium"] = mesh
	return mesh


## Bilobed brain seated tightly inside the cranium.
static func brain_dome() -> ArrayMesh:
	if _cache.has("brain_dome"):
		return _cache["brain_dome"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	_add_ellipsoid(v, n, uv, idx, Vector3(-0.025, 0.018, -0.004), Vector3(0.036, 0.056, 0.068), Basis.IDENTITY, 9, 12, 0.08, 3.1)
	_add_ellipsoid(v, n, uv, idx, Vector3(0.025, 0.018, -0.004), Vector3(0.036, 0.056, 0.068), Basis.IDENTITY, 9, 12, 0.08, 6.4)
	var mesh := _finalize(v, n, uv, idx)
	_cache["brain_dome"] = mesh
	return mesh


## Jagged shattered cranial bone plate (3 variants) for head pops!
static func skull_shard(variant: int = 0) -> ArrayMesh:
	var key := "skull_shard_%d" % (variant % 3)
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var s := float((variant % 3) + 1)
	var rot := Basis.from_euler(Vector3(0.2 * s, 0.4 * s, -0.3))
	_add_ellipsoid(v, n, uv, idx, Vector3.ZERO, Vector3(0.042, 0.010, 0.036), rot, 6, 9, 0.24, s * 4.3)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Glossy convoluted wet brain chunk (3 variants) for head pops!
static func brain_chunk(variant: int = 0) -> ArrayMesh:
	var key := "brain_chunk_%d" % (variant % 3)
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var s := float((variant % 3) + 1)
	_add_ellipsoid(v, n, uv, idx, Vector3.ZERO, Vector3(0.032, 0.024, 0.038), Basis.IDENTITY, 8, 10, 0.22, s * 5.7)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Limb bone shaft (humerus/femur single or radius+ulna / tibia+fibula paired).
static func long_bone(length: float, radius: float, paired: bool = false) -> ArrayMesh:
	var key := "bone_%.3f_%.3f_%s" % [length, radius, str(paired)]
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var offsets: Array[float] = [0.0]
	if paired:
		offsets = [-radius * 0.72, radius * 0.72]
	for ox in offsets:
		var r := radius * (0.64 if paired else 1.0)
		var pts: Array[Vector3] = [
			Vector3(ox, 0.0, 0.0),
			Vector3(ox, length * 0.16, 0.0),
			Vector3(ox, length * 0.50, 0.0),
			Vector3(ox, length * 0.84, 0.0),
			Vector3(ox, length, 0.0),
		]
		_add_tube(v, n, uv, idx, pts, [r * 1.45, r * 0.96, r * 0.86, r * 0.96, r * 1.45], 7, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Splintered broken ivory bone stub protruding slightly from a severed stump.
static func broken_bone_stub() -> ArrayMesh:
	if _cache.has("broken_bone_stub"):
		return _cache["broken_bone_stub"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var pts: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.45, 0.0),
		Vector3(0.06, 0.85, -0.04),
		Vector3(0.14, 1.0, -0.08),
	]
	_add_tube(v, n, uv, idx, pts, [1.0, 0.88, 0.56, 0.22], 7, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache["broken_bone_stub"] = mesh
	return mesh


## Chunky asymmetric wet meat slab (4 variants) for bursts and impacts.
static func meat_slab(variant: int = 0) -> ArrayMesh:
	var key := "meat_slab_%d" % (variant % 4)
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var s := float((variant % 4) + 1)
	var presets: Array[Vector3] = [
		Vector3(0.044, 0.026, 0.036),
		Vector3(0.038, 0.032, 0.046),
		Vector3(0.052, 0.022, 0.032),
		Vector3(0.034, 0.028, 0.034),
	]
	var rads := presets[variant % 4]
	_add_ellipsoid(v, n, uv, idx, Vector3.ZERO, rads, Basis.IDENTITY, 8, 10, 0.24, s * 6.3)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Recessed ragged wet meat socket for severed stumps (local +Y = outward cut normal).
## Uses radial UV (0.5,0.5 center -> rim at radius 0.5) matching `is_cross_section = true`.
static func stump_socket(radius: float, depth: float = 0.032) -> ArrayMesh:
	var key := "stump_%.3f_%.3f" % [radius, depth]
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var segs := 18
	# Outer torn rim ring.
	for i in segs:
		var ang := TAU * float(i) / float(segs)
		var wob := 1.0 + 0.09 * sin(ang * 3.0 + 1.2) + 0.05 * cos(ang * 7.0 - 0.8)
		var dip := -0.008 * (0.5 + 0.5 * sin(ang * 5.0 + 2.1))
		v.append(Vector3(cos(ang) * radius * wob, dip, sin(ang) * radius * wob))
		n.append(Vector3(cos(ang) * 0.25, 0.96, sin(ang) * 0.25).normalized())
		uv.append(Vector2(0.5 + cos(ang) * 0.5, 0.5 + sin(ang) * 0.5))
	# Recessed mid-wall ring.
	var mid_base := v.size()
	for i in segs:
		var ang := TAU * float(i) / float(segs)
		var r_mid := radius * 0.58 * (1.0 + 0.07 * cos(ang * 4.0 + 0.5))
		v.append(Vector3(cos(ang) * r_mid, -depth * 0.72, sin(ang) * r_mid))
		n.append(Vector3(-cos(ang) * 0.45, 0.89, -sin(ang) * 0.45).normalized())
		uv.append(Vector2(0.5 + cos(ang) * 0.29, 0.5 + sin(ang) * 0.29))
	# Deep center floor.
	var c_idx := v.size()
	v.append(Vector3(0.0, -depth, 0.0))
	n.append(Vector3.UP)
	uv.append(Vector2(0.5, 0.5))
	# Outward-facing triangles (+Y reference point above bowl).
	var ref := Vector3(0.0, -depth * 2.5, 0.0)
	for i in segs:
		var nxt := (i + 1) % segs
		_push_tri(v, idx, i, nxt, mid_base + nxt, ref)
		_push_tri(v, idx, i, mid_base + nxt, mid_base + i, ref)
		_push_tri(v, idx, mid_base + i, mid_base + nxt, c_idx, ref)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Watertight solid ellipsoid muscle volume with bind-space CUSTOM0 baked in so
## chest/belly anterior muscle layers respond to the exact same 24-slot GPU
## `wound_tex` as the outer garment shell.
static func muscle_core_ellipsoid(
	bone_rest: Transform3D,
	local_offset: Vector3,
	radii: Vector3,
	rings: int = 12,
	segs: int = 18
) -> ArrayMesh:
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	_add_ellipsoid(v, n, uv, idx, Vector3.ZERO, radii, Basis.IDENTITY, rings, segs, 0.03, 2.1)
	var c0 := PackedFloat32Array()
	c0.resize(v.size() * 4)
	var b := bone_rest.basis.orthonormalized()
	var origin := bone_rest.origin + b * local_offset
	for i in v.size():
		var bp := origin + b * v[i]
		c0[i * 4 + 0] = bp.x
		c0[i * 4 + 1] = bp.y
		c0[i * 4 + 2] = bp.z
		c0[i * 4 + 3] = 1.0
	return _finalize(v, n, uv, idx, c0)


## Bean-shaped kidney (side = +1 left, -1 right) with a renal vessel stub.
static func kidney(side: float = 1.0) -> ArrayMesh:
	var key := "kidney_L" if side >= 0.0 else "kidney_R"
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	_add_ellipsoid(v, n, uv, idx, Vector3(0.0, 0.016, 0.0), Vector3(0.020, 0.024, 0.016), Basis.from_euler(Vector3(0, 0, side * 0.25)), 7, 10, 0.06, 2.2)
	_add_ellipsoid(v, n, uv, idx, Vector3(side * 0.004, -0.016, 0.0), Vector3(0.019, 0.023, 0.015), Basis.from_euler(Vector3(0, 0, -side * 0.25)), 7, 10, 0.06, 3.9)
	_add_tube(v, n, uv, idx, [Vector3(-side * 0.014, 0.0, 0.0), Vector3(-side * 0.030, 0.004, 0.004)], [0.006, 0.004], 6, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Curved J-shaped stomach bag.
static func stomach() -> ArrayMesh:
	if _cache.has("stomach"):
		return _cache["stomach"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	for i in 9:
		var t := float(i) / 8.0
		var a := lerpf(-0.4, PI * 0.95, t)
		pts.append(Vector3(cos(a) * 0.040, sin(a) * 0.034 - 0.006, sin(t * PI) * 0.008))
		rads.append(lerpf(0.012, 0.030, sin(t * PI * 0.85 + 0.15)))
	_add_tube(v, n, uv, idx, pts, rads, 10, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache["stomach"] = mesh
	return mesh


## Flat curved spleen.
static func spleen() -> ArrayMesh:
	if _cache.has("spleen"):
		return _cache["spleen"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	_add_ellipsoid(v, n, uv, idx, Vector3.ZERO, Vector3(0.016, 0.034, 0.024), Basis.from_euler(Vector3(0.2, 0.4, 0.1)), 7, 10, 0.08, 5.5)
	var mesh := _finalize(v, n, uv, idx)
	_cache["spleen"] = mesh
	return mesh


## Long ragged strip of torn muscle (4 variants).
static func muscle_strip(variant: int = 0) -> ArrayMesh:
	var key := "muscle_strip_%d" % (variant % 4)
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var s := float(variant % 4) + 1.0
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	var length := 0.10 + 0.025 * s
	for i in 7:
		var t := float(i) / 6.0
		pts.append(Vector3(sin(t * 5.0 + s) * 0.012, (t - 0.5) * length, cos(t * 4.0 + s * 2.0) * 0.008))
		rads.append(lerpf(0.006, 0.014, sin(t * PI)) * (1.0 + 0.3 * sin(t * 13.0 + s)))
	_add_tube(v, n, uv, idx, pts, rads, 5, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Lumpy yellow fat / tissue chunk (3 variants).
static func fat_chunk(variant: int = 0) -> ArrayMesh:
	var key := "fat_chunk_%d" % (variant % 3)
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var s := float(variant % 3) + 1.0
	_add_ellipsoid(v, n, uv, idx, Vector3.ZERO, Vector3(0.020, 0.014, 0.018) * (0.8 + s * 0.15), Basis.IDENTITY, 6, 8, 0.32, s * 7.7)
	_add_ellipsoid(v, n, uv, idx, Vector3(0.012, 0.006, 0.0), Vector3(0.011, 0.009, 0.010), Basis.IDENTITY, 5, 6, 0.25, s * 3.1)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Jagged flat shard of pelvis / scapula bone (2 variants).
static func flat_bone_shard(variant: int = 0) -> ArrayMesh:
	var key := "flat_bone_%d" % (variant % 2)
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var s := float(variant % 2) + 1.0
	_add_ellipsoid(v, n, uv, idx, Vector3.ZERO, Vector3(0.050, 0.012, 0.036), Basis.from_euler(Vector3(0.1 * s, 0.6 * s, 0.0)), 6, 10, 0.30, s * 9.1)
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Short ridged trachea stub protruding from a neck stump (+Y up).
static func trachea_stub() -> ArrayMesh:
	if _cache.has("trachea_stub"):
		return _cache["trachea_stub"]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	for i in 6:
		var t := float(i) / 5.0
		pts.append(Vector3(0.0, t * 0.030 - 0.012, 0.0))
		rads.append(0.0105 if i % 2 == 0 else 0.0118)
	_add_tube(v, n, uv, idx, pts, rads, 10, true)
	var mesh := _finalize(v, n, uv, idx)
	_cache["trachea_stub"] = mesh
	return mesh


## Short inward flesh sleeve for stump openings (+Y = outward cut normal).
## Forms the cylindrical "inside of the bowl" walls so looking into a severed
## shoulder / hip / elbow never shows empty void past the socket floor.
static func stump_flesh_sleeve(radius: float, depth: float = 0.045) -> ArrayMesh:
	var key := "sleeve_%.3f_%.3f" % [radius, depth]
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	var segs := 16
	var outer_base := 0
	for i in segs:
		var ang := TAU * float(i) / float(segs)
		var wob := 1.0 + 0.06 * sin(ang * 4.0 + 0.8)
		v.append(Vector3(cos(ang) * radius * wob, 0.002, sin(ang) * radius * wob))
		n.append(Vector3(cos(ang), 0.15, sin(ang)).normalized())
		uv.append(Vector2(float(i) / float(segs), 0.0))
	var outer_bot := v.size()
	for i in segs:
		var ang := TAU * float(i) / float(segs)
		var wob := 1.0 + 0.05 * cos(ang * 3.0 - 0.4)
		v.append(Vector3(cos(ang) * radius * wob * 0.96, -depth, sin(ang) * radius * wob * 0.96))
		n.append(Vector3(cos(ang), -0.1, sin(ang)).normalized())
		uv.append(Vector2(float(i) / float(segs), 1.0))
	var inner_top := v.size()
	var r_in := radius * 0.62
	for i in segs:
		var ang := TAU * float(i) / float(segs)
		v.append(Vector3(cos(ang) * r_in, -0.004, sin(ang) * r_in))
		n.append(Vector3(-cos(ang), 0.2, -sin(ang)).normalized())
		uv.append(Vector2(float(i) / float(segs), 0.15))
	var inner_bot := v.size()
	for i in segs:
		var ang := TAU * float(i) / float(segs)
		v.append(Vector3(cos(ang) * r_in * 0.9, -depth * 0.92, sin(ang) * r_in * 0.9))
		n.append(Vector3(-cos(ang), 0.05, -sin(ang)).normalized())
		uv.append(Vector2(float(i) / float(segs), 0.9))
	var ref_out := Vector3(0.0, -depth * 0.5, 0.0)
	for i in segs:
		var nxt := (i + 1) % segs
		# Outer wall facing outward.
		_push_tri(v, idx, outer_base + i, outer_base + nxt, outer_bot + nxt, ref_out)
		_push_tri(v, idx, outer_base + i, outer_bot + nxt, outer_bot + i, ref_out)
		# Inner wall facing the cavity (bowl inside).
		var ref_in := Vector3(cos(TAU * float(i) / float(segs)) * radius * 2.0, -depth * 0.5, sin(TAU * float(i) / float(segs)) * radius * 2.0)
		_push_tri(v, idx, inner_top + i, inner_bot + i, inner_bot + nxt, ref_in)
		_push_tri(v, idx, inner_top + i, inner_bot + nxt, inner_top + nxt, ref_in)
		# Rim between outer and inner at the cut face.
		_push_tri(v, idx, outer_base + i, inner_top + nxt, outer_base + nxt, Vector3(0.0, 1.0, 0.0))
		_push_tri(v, idx, outer_base + i, inner_top + i, inner_top + nxt, Vector3(0.0, 1.0, 0.0))
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh


## Ring of torn, jagged skin/flesh flaps curling up and outward around a stump
## rim (+Y = outward cut normal). UV.y = 0 at the base, 1 at the flap tip.
static func torn_flap_ring(radius: float, height: float = 0.022, flaps: int = 11) -> ArrayMesh:
	var key := "flaps_%.3f_%.3f_%d" % [radius, height, flaps]
	if _cache.has(key):
		return _cache[key]
	var v := PackedVector3Array(); var n := PackedVector3Array()
	var uv := PackedVector2Array(); var idx := PackedInt32Array()
	for f in flaps:
		var a0 := TAU * (float(f) + 0.08) / float(flaps)
		var a1 := TAU * (float(f) + 0.92) / float(flaps)
		var am := (a0 + a1) * 0.5
		var h := height * (0.55 + 0.45 * absf(sin(float(f) * 2.37 + 0.7)))
		var flare := 1.0 + 0.30 * absf(cos(float(f) * 1.91))
		var b0 := Vector3(cos(a0), 0.0, sin(a0)) * radius
		var b1 := Vector3(cos(a1), 0.0, sin(a1)) * radius
		var tip := Vector3(cos(am) * radius * flare, h, sin(am) * radius * flare)
		var base := v.size()
		var out_n := Vector3(cos(am), 0.6, sin(am)).normalized()
		v.append(b0); n.append(out_n); uv.append(Vector2(0.0, 0.0))
		v.append(b1); n.append(out_n); uv.append(Vector2(1.0, 0.0))
		v.append(tip); n.append(out_n); uv.append(Vector2(0.5, 1.0))
		_push_tri(v, idx, base, base + 1, base + 2, Vector3(0.0, h * 0.4, 0.0))
	var mesh := _finalize(v, n, uv, idx)
	_cache[key] = mesh
	return mesh

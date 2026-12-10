class_name VisceralMeshSlicer
extends RefCounted

## Runtime plane slicer for detached gib meshes (limbs, heads, organs).
##
## Splits every surface of a mesh by a plane, keeps the original materials, and
## welds a cross-section cap onto each side. Caps use radial UVs so the muscle
## shader's cross-section mode draws fat rim, muscle and marrow on them.
## Returned meshes are re-centred on their own centroid.

const EPS := 0.00001

## Torn skin flap material for cut rims (set by VisceralCharacter).
static var flap_material: Material = null


## Builds a raw, uneven cut face instead of a flat disc: concentric rings pulled in
## from the real cut outline, pushed into the meat by varying depths with lumpy
## noise, faceted shading, and torn skin flaps curling off the rim.
##   ring   : cut outline points (ordered around `center`), in mesh space
##   normal : outward cut-face normal
static func append_ragged_cap(
	mesh: ArrayMesh,
	center: Vector3,
	ring: PackedVector3Array,
	normal: Vector3,
	cap_material: Material,
	seed: float,
	with_flaps: bool = true
) -> void:
	var n_ring := ring.size()
	if n_ring < 3:
		return
	var n := normal.normalized()
	var t := n.cross(Vector3.UP)
	if t.length_squared() < 0.0001:
		t = n.cross(Vector3.RIGHT)
	t = t.normalized()
	var b := n.cross(t).normalized()
	var radius := 0.001
	for p in ring:
		radius = maxf(radius, (p - center).length())

	var scales := [1.0, 0.80, 0.55, 0.28]
	var depths := [0.0, 0.12, 0.20, 0.14]
	var rows: Array = []
	for k in scales.size():
		var row := PackedVector3Array()
		for j in n_ring:
			var p := ring[j]
			if k > 0:
				var h := _hash3(float(j) * 1.37 + seed, float(k) * 2.11 + seed * 0.7)
				var h2 := _hash3(float(j) * 3.91 - seed, float(k) * 0.53 + seed)
				var radial := (p - center) * float(scales[k]) * (0.88 + h * 0.24)
				# Mostly recessed meat with occasional bulging chunks.
				var dep := radius * (float(depths[k]) + (h2 - 0.5) * 0.16)
				if h2 > 0.86:
					dep -= radius * 0.14
				p = center + radial - n * dep
			row.append(p)
		rows.append(row)
	var tip := center - n * radius * (0.10 + (_hash3(seed, 9.1) - 0.5) * 0.10)

	var cv := PackedVector3Array()
	var cn := PackedVector3Array()
	var cuv := PackedVector2Array()
	for k in rows.size() - 1:
		var r0: PackedVector3Array = rows[k]
		var r1: PackedVector3Array = rows[k + 1]
		for j in n_ring:
			var j2 := (j + 1) % n_ring
			_cap_tri(cv, cn, cuv, r0[j], r0[j2], r1[j2], n, center, t, b, radius)
			_cap_tri(cv, cn, cuv, r0[j], r1[j2], r1[j], n, center, t, b, radius)
	var last: PackedVector3Array = rows[rows.size() - 1]
	for j in n_ring:
		_cap_tri(cv, cn, cuv, last[j], last[(j + 1) % n_ring], tip, n, center, t, b, radius)
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = cv
	arr[Mesh.ARRAY_NORMAL] = cn
	arr[Mesh.ARRAY_TEX_UV] = cuv
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(mesh.get_surface_count() - 1, cap_material)

	if not with_flaps or flap_material == null:
		return
	# Torn skin flaps curling up and out from the rim.
	var fv := PackedVector3Array()
	var fn := PackedVector3Array()
	var fuv := PackedVector2Array()
	for j in n_ring:
		var a := ring[j]
		var c := ring[(j + 1) % n_ring]
		if a.distance_to(c) < radius * 0.05:
			continue
		var h := _hash3(float(j) * 5.3 + seed, seed * 1.9)
		if h < 0.35:
			continue
		var mid := (a + c) * 0.5
		var out_dir := (mid - center).normalized()
		var flap_tip := mid + out_dir * radius * (0.05 + h * 0.14) + n * radius * (0.12 + h * 0.30)
		var fnrm := (out_dir + n).normalized()
		for vert in [[a, Vector2(0.0, 0.0)], [c, Vector2(1.0, 0.0)], [flap_tip, Vector2(0.5, 1.0)]]:
			fv.append(vert[0])
			fn.append(fnrm)
			fuv.append(vert[1])
	if fv.is_empty():
		return
	var farr: Array = []
	farr.resize(Mesh.ARRAY_MAX)
	farr[Mesh.ARRAY_VERTEX] = fv
	farr[Mesh.ARRAY_NORMAL] = fn
	farr[Mesh.ARRAY_TEX_UV] = fuv
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, farr)
	mesh.surface_set_material(mesh.get_surface_count() - 1, flap_material)


static func _cap_tri(
	cv: PackedVector3Array, cn: PackedVector3Array, cuv: PackedVector2Array,
	a: Vector3, b2: Vector3, c: Vector3, n: Vector3,
	center: Vector3, t: Vector3, b: Vector3, radius: float
) -> void:
	var fnrm := (b2 - a).cross(c - a)
	if fnrm.length_squared() < 1e-14:
		return
	fnrm = fnrm.normalized()
	if fnrm.dot(n) < 0.0:
		fnrm = -fnrm
	# Godot's front faces wind clockwise as seen from the normal side.
	var order := [a, b2, c] if (c - a).cross(b2 - a).dot(n) >= 0.0 else [a, c, b2]
	for p in order:
		cv.append(p)
		cn.append((fnrm * 0.7 + n * 0.3).normalized())
		var d: Vector3 = p - center
		cuv.append(Vector2(0.5 + d.dot(t) / (2.0 * radius), 0.5 + d.dot(b) / (2.0 * radius)))


static func _hash3(x: float, y: float) -> float:
	return fposmod(sin(x * 127.1 + y * 311.7) * 43758.5453, 1.0)


## Returns {} when the plane misses the mesh. Otherwise:
##   pos_mesh / neg_mesh   : ArrayMesh, centred on pos_centroid / neg_centroid
##   pos_centroid / neg_centroid : Vector3 in the source mesh space
##   pos_points / neg_points     : convex-hull points (piece-local)
##   cap_center, cap_radius      : source-mesh-space cut centre and size
static func slice(
	mesh: Mesh,
	plane_point: Vector3,
	plane_normal: Vector3,
	cap_material: Material
) -> Dictionary:
	if mesh == null:
		return {}
	var n := plane_normal.normalized()
	var pos_surfs: Array = []
	var neg_surfs: Array = []
	var cut_pts := PackedVector3Array()

	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if verts.is_empty():
			continue
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var ids: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var has_n := norms.size() == verts.size()
		var has_uv := uvs.size() == verts.size()
		var tri_count := ids.size() / 3 if not ids.is_empty() else verts.size() / 3

		var pos := {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array()}
		var neg := {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array()}

		for t in tri_count:
			var i0 := ids[t * 3] if not ids.is_empty() else t * 3
			var i1 := ids[t * 3 + 1] if not ids.is_empty() else t * 3 + 1
			var i2 := ids[t * 3 + 2] if not ids.is_empty() else t * 3 + 2
			var tri := [
				_vert(verts, norms, uvs, i0, has_n, has_uv),
				_vert(verts, norms, uvs, i1, has_n, has_uv),
				_vert(verts, norms, uvs, i2, has_n, has_uv),
			]
			var d0 := n.dot(tri[0]["p"] - plane_point)
			var d1 := n.dot(tri[1]["p"] - plane_point)
			var d2 := n.dot(tri[2]["p"] - plane_point)
			if d0 >= -EPS and d1 >= -EPS and d2 >= -EPS:
				_emit_poly(pos, tri)
			elif d0 <= EPS and d1 <= EPS and d2 <= EPS:
				_emit_poly(neg, tri)
			else:
				var dists := [d0, d1, d2]
				_emit_poly(pos, _clip(tri, dists, true, cut_pts))
				_emit_poly(neg, _clip(tri, dists, false, PackedVector3Array()))

		if not (pos["v"] as PackedVector3Array).is_empty():
			pos["material"] = mesh.surface_get_material(s)
			pos_surfs.append(pos)
		if not (neg["v"] as PackedVector3Array).is_empty():
			neg["material"] = mesh.surface_get_material(s)
			neg_surfs.append(neg)

	if pos_surfs.is_empty() or neg_surfs.is_empty() or cut_pts.size() < 3:
		return {}

	var cap := _build_cap(cut_pts, n)
	var pos_res := _assemble(pos_surfs, cap, -n, cap_material)
	var neg_res := _assemble(neg_surfs, cap, n, cap_material)
	return {
		"pos_mesh": pos_res["mesh"],
		"neg_mesh": neg_res["mesh"],
		"pos_centroid": pos_res["centroid"],
		"neg_centroid": neg_res["centroid"],
		"pos_points": pos_res["points"],
		"neg_points": neg_res["points"],
		"cap_center": cap["center"],
		"cap_radius": cap["radius"],
	}


static func _vert(
	verts: PackedVector3Array, norms: PackedVector3Array, uvs: PackedVector2Array,
	i: int, has_n: bool, has_uv: bool
) -> Dictionary:
	return {
		"p": verts[i],
		"n": norms[i] if has_n else Vector3.UP,
		"uv": uvs[i] if has_uv else Vector2.ZERO,
	}


static func _lerp(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	return {
		"p": (a["p"] as Vector3).lerp(b["p"], t),
		"n": (a["n"] as Vector3).lerp(b["n"], t).normalized(),
		"uv": (a["uv"] as Vector2).lerp(b["uv"], t),
	}


## Sutherland-Hodgman clip of one triangle against the plane half-space.
static func _clip(tri: Array, dists: Array, keep_pos: bool, cut_out: PackedVector3Array) -> Array:
	var out: Array = []
	for i in 3:
		var a: Dictionary = tri[i]
		var b: Dictionary = tri[(i + 1) % 3]
		var da: float = dists[i]
		var db: float = dists[(i + 1) % 3]
		var a_in := da >= 0.0 if keep_pos else da <= 0.0
		var b_in := db >= 0.0 if keep_pos else db <= 0.0
		if a_in:
			out.append(a)
		if a_in != b_in:
			var t := da / (da - db)
			var x := _lerp(a, b, t)
			out.append(x)
			cut_out.append(x["p"])
	return out


static func _emit_poly(dst: Dictionary, poly: Array) -> void:
	if poly.size() < 3:
		return
	var v: PackedVector3Array = dst["v"]
	var nn: PackedVector3Array = dst["n"]
	var uv: PackedVector2Array = dst["uv"]
	for k in range(1, poly.size() - 1):
		for vert in [poly[0], poly[k], poly[k + 1]]:
			v.append(vert["p"])
			nn.append(vert["n"])
			uv.append(vert["uv"])
	dst["v"] = v
	dst["n"] = nn
	dst["uv"] = uv


## Orders the cut points around their centroid so the cap can be fan-triangulated.
static func _build_cap(cut_pts: PackedVector3Array, n: Vector3) -> Dictionary:
	var c := Vector3.ZERO
	for p in cut_pts:
		c += p
	c /= float(cut_pts.size())
	var t := n.cross(Vector3.UP)
	if t.length_squared() < 0.0001:
		t = n.cross(Vector3.RIGHT)
	t = t.normalized()
	var b := n.cross(t).normalized()
	var entries: Array = []
	var radius := 0.001
	for p in cut_pts:
		var d := p - c
		var x := d.dot(t)
		var y := d.dot(b)
		radius = maxf(radius, Vector2(x, y).length())
		entries.append({"p": p, "a": atan2(y, x), "x": x, "y": y})
	entries.sort_custom(func(e1, e2): return e1["a"] < e2["a"])
	# Drop near-duplicate points produced by shared triangle edges.
	var ring: Array = []
	for e in entries:
		if ring.is_empty() or (ring[-1]["p"] as Vector3).distance_squared_to(e["p"]) > 0.0000004:
			ring.append(e)
	return {"center": c, "ring": ring, "radius": radius}


static func _assemble(surfs: Array, cap: Dictionary, cap_normal: Vector3, cap_material: Material) -> Dictionary:
	var centroid := Vector3.ZERO
	var count := 0
	for s in surfs:
		for p in (s["v"] as PackedVector3Array):
			centroid += p
			count += 1
	centroid /= float(maxi(count, 1))

	var mesh := ArrayMesh.new()
	var pts := PackedVector3Array()
	for s in surfs:
		var v: PackedVector3Array = s["v"]
		var local := PackedVector3Array()
		local.resize(v.size())
		for i in v.size():
			local[i] = v[i] - centroid
			if i % 5 == 0:
				pts.append(local[i])
		var arr: Array = []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = local
		arr[Mesh.ARRAY_NORMAL] = s["n"]
		arr[Mesh.ARRAY_TEX_UV] = s["uv"]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, s["material"])

	var ring: Array = cap["ring"]
	if ring.size() >= 3:
		var c: Vector3 = cap["center"]
		var outline := PackedVector3Array()
		for e in ring:
			var lp: Vector3 = (e["p"] as Vector3) - centroid
			outline.append(lp)
			pts.append(lp)
		append_ragged_cap(mesh, c - centroid, outline, cap_normal, cap_material, float(ring.size()) * 0.37 + c.x * 13.0, cap_material != null)
	return {"mesh": mesh, "centroid": centroid, "points": pts}

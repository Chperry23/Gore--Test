extends SceneTree
## Bakes the pistol slide's softened mesh.
##
##   godot --headless --path . -s res://tools/make_slide_mesh.gd
##   -> assets/guns/custom/receiver_slide_basic.tres
##   -> assets/guns/custom/receiver_slide_compact.tres
##
## The slide was the one raw cuboid left on the starter pistol: four 90 degree
## corners catch the torch light as hard creases and read as a printed brick
## instead of a machined top end. This builds the same outside dimensions with a
## 5 mm fillet on every edge, so the silhouette and every mount measurement stay
## exactly where the grid put them while the highlight rolls around the edge.
##
## The mesh is baked rather than generated at runtime because the receivers are
## plain `.tscn` scenes: an ArrayMesh resource keeps them declarative and lets
## the same surface be measured, exported to Blender and drawn without a
## `_ready` hook. Run this script again after changing a size or the radius.

const BODY := preload("res://assets/materials/gun_mat_body.tres")
const OUT_DIR := "res://assets/guns/custom"
const RADIUS := 0.005
## Three rings per quarter circle is the first count whose highlight reads as a
## curve at the gun's 0.5 m presentation distance.
const SEGMENTS := 3
## The two pistol receivers share height and depth; only the length differs.
const SIZES := {
	"receiver_slide_basic": Vector3(0.112, 0.05, 0.036),
	"receiver_slide_compact": Vector3(0.075, 0.05, 0.036),
}


func _initialize() -> void:
	var error := DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path(OUT_DIR))
	if error != OK and error != ERR_ALREADY_EXISTS:
		printerr("cannot create %s: %s" % [OUT_DIR, error_string(error)])
		quit(1)
		return
	var failures := 0
	for id in SIZES:
		var mesh := _rounded_box(SIZES[id], RADIUS)
		if mesh == null or mesh.get_surface_count() == 0:
			printerr("%s: no surface built" % id)
			failures += 1
			continue
		mesh.surface_set_material(0, BODY)
		var path := "%s/%s.tres" % [OUT_DIR, id]
		var result := ResourceSaver.save(mesh, path)
		if result != OK:
			printerr("%s: save failed (%s)" % [path, error_string(result)])
			failures += 1
			continue
		var box := mesh.get_aabb()
		if not box.size.is_equal_approx(SIZES[id]):
			# The fillet must never change the outside dimensions: every mount on
			# the receivers is measured from them.
			printerr("%s: aabb %s does not match authored %s" % [id,
				str(box.size), str(SIZES[id])])
			failures += 1
			continue
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		# SurfaceTool may commit either form; ARRAY_INDEX is null when the
		# surface is non-indexed, so it cannot be typed as PackedInt32Array.
		var indices = arrays[Mesh.ARRAY_INDEX]
		var triangles: int = (indices.size() if indices != null else vertices.size()) / 3
		print("  %-24s %3d tris  aabb %s" % [id, triangles,
			str(box.size.snapped(Vector3.ONE * 0.0001))])
	print("saved %d slide meshes to %s" % [SIZES.size() - failures, OUT_DIR])
	quit(0 if failures == 0 else 1)


## A box whose twelve edges and eight corners are filleted with [param radius].
## Flat faces, quarter-cylinder edges and sphere-octant corners are generated
## separately so the normals stay analytically exact: the face normal hands over
## to the fillet without a shading seam, which is what stops the edge reading as
## a hard crease even though the geometry is still low-poly.
func _rounded_box(size: Vector3, radius: float) -> ArrayMesh:
	var half := size * 0.5
	var r := clampf(radius, 0.0005, minf(half.x, minf(half.y, half.z)) * 0.9)
	var core := half - Vector3.ONE * r
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for axis in 3:
		for sign in [-1.0, 1.0]:
			_add_face(tool, core, axis, sign)
	for axis in 3:
		var first := (axis + 1) % 3
		var second := (axis + 2) % 3
		for s1 in [-1.0, 1.0]:
			for s2 in [-1.0, 1.0]:
				_add_edge(tool, core, axis, first, second, s1, s2, r)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_add_corner(tool, core, Vector3(sx, sy, sz), r)
	# The faces are emitted as independent triangles; index() welds rows that
	# share a position, normal and UV, so Blender opens a clean surface instead
	# of a triangle soup. The silhouette, normals and triangle count are the same.
	tool.index()
	return tool.commit()


func _add_face(tool: SurfaceTool, core: Vector3, axis: int, sign: float) -> void:
	var normal := Vector3.ZERO
	normal[axis] = sign
	var first := (axis + 1) % 3
	var second := (axis + 2) % 3
	var u := Vector3.ZERO
	u[first] = core[first]
	var v := Vector3.ZERO
	v[second] = core[second]
	var centre := Vector3.ZERO
	centre[axis] = core[axis] * sign
	_add_quad(tool, centre - u - v, centre - u + v, centre + u + v, centre + u - v,
		normal, normal, normal, normal)


func _add_edge(tool: SurfaceTool, core: Vector3, axis: int, first: int, second: int,
		s1: float, s2: float, radius: float) -> void:
	var rings: Array[Dictionary] = []
	for step in SEGMENTS + 1:
		var theta := float(step) / float(SEGMENTS) * PI * 0.5
		var normal := Vector3.ZERO
		normal[first] = s1 * cos(theta)
		normal[second] = s2 * sin(theta)
		var offset := Vector3.ZERO
		offset[first] = s1 * (core[first] + radius * cos(theta))
		offset[second] = s2 * (core[second] + radius * sin(theta))
		var low := offset
		low[axis] = -core[axis]
		var high := offset
		high[axis] = core[axis]
		rings.append({"low": low, "high": high, "normal": normal})
	for step in SEGMENTS:
		var a := rings[step]
		var b := rings[step + 1]
		_add_quad(tool, a["low"], a["high"], b["high"], b["low"],
			a["normal"], a["normal"], b["normal"], b["normal"])


## One octant of a sphere: the fillet's corner. The pole triangle fan is written
## before the ring quads so no zero-area quad is emitted at alpha = 0.
func _add_corner(tool: SurfaceTool, core: Vector3, signs: Vector3, radius: float) -> void:
	var centre := Vector3(core.x * signs.x, core.y * signs.y, core.z * signs.z)
	var rings: Array[Array] = []
	for step in SEGMENTS + 1:
		var alpha := float(step) / float(SEGMENTS) * PI * 0.5
		var ring: Array[Dictionary] = []
		for around in SEGMENTS + 1:
			var beta := float(around) / float(SEGMENTS) * PI * 0.5
			var normal := Vector3(
				signs.x * cos(alpha),
				signs.y * sin(alpha) * cos(beta),
				signs.z * sin(alpha) * sin(beta))
			ring.append({"point": centre + normal * radius, "normal": normal})
		rings.append(ring)
	var pole: Dictionary = rings[0][0]
	var first_ring: Array = rings[1]
	for around in SEGMENTS:
		_add_triangle(tool, pole["point"], first_ring[around]["point"],
			first_ring[around + 1]["point"], pole["normal"],
			first_ring[around]["normal"], first_ring[around + 1]["normal"])
	for step in range(1, SEGMENTS):
		var inner: Array = rings[step]
		var outer: Array = rings[step + 1]
		for around in SEGMENTS:
			_add_quad(tool,
				inner[around]["point"], inner[around + 1]["point"],
				outer[around + 1]["point"], outer[around]["point"],
				inner[around]["normal"], inner[around + 1]["normal"],
				outer[around + 1]["normal"], outer[around]["normal"])


## Godot treats clockwise triangles as front faces, so a quad is emitted in the
## order whose counter-clockwise normal points away from the surface normal.
func _add_quad(tool: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		n0: Vector3, n1: Vector3, n2: Vector3, n3: Vector3) -> void:
	var geometric := (p1 - p0).cross(p2 - p0)
	var average := (n0 + n1 + n2 + n3).normalized()
	if geometric.dot(average) > 0.0:
		var swap_point := p1
		p1 = p3
		p3 = swap_point
		var swap_normal := n1
		n1 = n3
		n3 = swap_normal
	_add_triangle(tool, p0, p1, p2, n0, n1, n2)
	_add_triangle(tool, p0, p2, p3, n0, n2, n3)


func _add_triangle(tool: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3,
		n0: Vector3, n1: Vector3, n2: Vector3) -> void:
	var geometric := (p1 - p0).cross(p2 - p0)
	var average := (n0 + n1 + n2).normalized()
	if geometric.dot(average) > 0.0:
		var swap_point := p1
		p1 = p2
		p2 = swap_point
		var swap_normal := n1
		n1 = n2
		n2 = swap_normal
	tool.set_normal(n0)
	tool.set_uv(Vector2(p0.x, p0.y))
	tool.add_vertex(p0)
	tool.set_normal(n1)
	tool.set_uv(Vector2(p1.x, p1.y))
	tool.add_vertex(p1)
	tool.set_normal(n2)
	tool.set_uv(Vector2(p2.x, p2.y))
	tool.add_vertex(p2)

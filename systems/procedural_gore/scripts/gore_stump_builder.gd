class_name GoreStumpBuilder
extends RefCounted

## Builds the retained-body cut covers when GoreCutCapBuilder cannot build a
## skinned cap (no usable boundary loop or no usable skin data): one fitted
## wet-tissue bowl for every cut, sized to the flesh at the neck and to the
## garment opening on a limb, plus a flattened cylinder as the last resort. Caps
## are placed at the sever plane and oriented by the parent-to-sever-root axis, so
## a skin seam that lies edge-on to the cut cannot turn into a vertical card.

var _mesh: CylinderMesh
var _material: Material


func _init(material: Material) -> void:
	_material = material
	_mesh = CylinderMesh.new()
	_mesh.top_radius = 1.0
	_mesh.bottom_radius = 1.0
	_mesh.height = 0.07
	_mesh.radial_segments = 12
	_mesh.rings = 1
	_mesh.cap_top = true
	_mesh.cap_bottom = true


func build(axis: Vector3, local_radius: float) -> MeshInstance3D:
	var stump := MeshInstance3D.new()
	stump.mesh = _mesh
	stump.material_override = _material
	var safe_axis := axis
	if safe_axis.length_squared() < 0.0001:
		safe_axis = Vector3.UP
	var stump_basis := Basis(Quaternion(Vector3.UP, safe_axis.normalized()))
	stump.transform = Transform3D(
		stump_basis.scaled_local(Vector3(local_radius, 1.0, local_radius)), Vector3.ZERO
	)
	return stump


## Deterministic -1..1 wobble. `seed_value` is a phase, not a state, so a
## seeded capture shows the same rim dip on every run. Shared with the
## socket's stored meat chunks, which must be as reproducible as the rim.
static func wobble_unit(seed_value: float) -> float:
	return fposmod(sin(seed_value * 12.9898 + 4.1414) * 43758.5453, 1.0) * 2.0 - 1.0


func _cap_wobble(seed_value: float) -> float:
	return wobble_unit(seed_value)


## One shallow inner-tissue bowl at the cut. `center_world` is the cut centre
## (the neck's sever plane or a limb's loop centre), `axis_world` is the
## parent-to-root direction and `radius_world` the measured opening. The bowl is
## attached to the parent bone, so it follows the torso; the recessed centre and
## wet material are what separate it from the old flat plug. `sink_meters` seats
## the rim inside the skin so a neck cut does not read as a plate resting on the
## collar.
func build_fitted_bowl(
	attachment: BoneAttachment3D,
	center_world: Vector3,
	axis_world: Vector3,
	radius_world: float,
	depth_meters: float,
	sink_meters: float = 0.0
) -> MeshInstance3D:
	if attachment == null or not attachment.is_inside_tree():
		return null
	if axis_world.length_squared() < 0.000001 or radius_world <= 0.0:
		return null
	var to_local := attachment.global_transform.affine_inverse()
	var skeleton_scale := maxf(attachment.global_transform.basis.get_scale().x, 0.0001)
	var local_depth := maxf(depth_meters, 0.0) / skeleton_scale
	var normal := (to_local.basis * axis_world).normalized()
	# Sink the rim toward the body so the bowl seats behind the skin edge;
	# a rim level with the cut plane showed as a lip hovering over the neck.
	var center := to_local * center_world - normal * (sink_meters / skeleton_scale)
	if normal.length_squared() < 0.0001:
		return null
	var radius := radius_world / skeleton_scale
	if radius <= 0.0001:
		return null
	var tangent := normal.cross(Vector3.UP)
	if tangent.length_squared() < 0.0001:
		tangent = normal.cross(Vector3.RIGHT)
	tangent = tangent.normalized()
	var bitangent := normal.cross(tangent).normalized()
	var segments := 16
	var bowl_depth := local_depth
	var inset_scale := 0.55
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var rim_dip := PackedFloat32Array()
	var inset_radius := PackedFloat32Array()
	var inset_depth := PackedFloat32Array()
	for i in segments:
		# The rim dips below the sever plane by a deterministic wobble so the
		# lip is torn rather than machined. It stays at the full radius: the
		# SeverStain annulus is sized from that radius and must start flush at
		# the rendered cap edge, with no gap between the cap and the ring.
		# The dip is a torn edge, not a saw: a 6% radial dip around 16 segment
		rim_dip.append(0.018 * (_cap_wobble(i * 2.37 + 8.0) * 0.5 + 0.5))
		inset_radius.append(radius * inset_scale * (1.0 - 0.08 * (_cap_wobble(i * 3.11 + 1.5) * 0.5 + 0.5)))
		inset_depth.append(bowl_depth * (0.90 + 0.12 * (_cap_wobble(i * 4.03 + 6.5) * 0.5 + 0.5)))
	for i in segments:
		var angle := TAU * float(i) / float(segments)
		var direction := tangent * cos(angle) + bitangent * sin(angle)
		vertices.append(center + direction * radius - normal * radius * rim_dip[i])
		# The rim keeps the cut normal; the wall normal tilts into the cavity so
		# the bowl is not shaded as one flat plate under the ceiling key.
		normals.append(normal)
		uvs.append(Vector2(0.5, 0.5) + Vector2(cos(angle), sin(angle)) * 0.5)
	var inset_base := vertices.size()
	for i in segments:
		var angle := TAU * float(i) / float(segments)
		var direction := tangent * cos(angle) + bitangent * sin(angle)
		vertices.append(
			center + direction * inset_radius[i] - normal * inset_depth[i]
		)
		var wall_normal := (
			normal * (radius - inset_radius[i]) - direction * inset_depth[i]
		).normalized()
		normals.append(wall_normal)
		uvs.append(
			Vector2(0.5, 0.5)
			+ Vector2(cos(angle), sin(angle)) * (0.5 * inset_radius[i] / radius)
		)
	var center_index := vertices.size()
	var floor_offset := (
			tangent * radius * 0.05 * _cap_wobble(2.7)
			+ bitangent * radius * 0.04 * _cap_wobble(9.1)
		)
	vertices.append(center + floor_offset - normal * bowl_depth * 1.70)
	normals.append(normal)
	uvs.append(
		Vector2(0.5, 0.5)
		+ Vector2(0.05 * _cap_wobble(2.7), 0.04 * _cap_wobble(9.1)) * 0.5
	)
	for i in segments:
		var next := (i + 1) % segments
		_append_triangle(indices, vertices, i, next, inset_base + next, normal)
		_append_triangle(indices, vertices, i, inset_base + next, inset_base + i, normal)
	for i in segments:
		var next := (i + 1) % segments
		_append_triangle(
			indices, vertices, inset_base + i, inset_base + next, center_index, normal
		)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _material)
	var stump := MeshInstance3D.new()
	stump.name = "FittedCutCap"
	stump.mesh = mesh
	stump.material_override = _material
	# Publish the world radius the cover was built at, so the sever ring and the
	# part gate read the cap that exists instead of the pre-scale figure.
	stump.set_meta("cap_radius_world", radius * skeleton_scale)
	return stump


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

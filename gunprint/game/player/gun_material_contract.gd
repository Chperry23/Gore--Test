extends RefCounted
## Renderer-independent material contract for printed parts.
##
## Imported GLBs can pack two surfaces (gunmetal + polymer) into one mesh. A
## single material_override cannot represent both, so multi-surface meshes are
## split into one MeshInstance per surface; every instance then carries an
## explicit override. This is used by both [GunAssembler] and the calibration
## scene, and it gives the dummy headless renderer the same non-null contract as
## the windowed renderer.

const PALETTE_BODY := preload("res://assets/materials/gun_mat_body.tres")
const PALETTE_DARK := preload("res://assets/materials/gun_mat_dark.tres")
const PALETTE_ACCENT := preload("res://assets/materials/gun_mat_accent.tres")
const PALETTE_PREFIX := "res://assets/materials/gun_mat_"
## Imported surfaces darker than this read as hardware (rails, collars, mags).
const DARK_LUMINANCE := 0.22


static func prepare(node: Node) -> void:
	var cache := {}
	_ensure_material_contract(node, cache)
	normalise_palette(node)


## One material language for the whole weapon. Imported packs bring their own
## greys (the Quaternius barrels ship a light grey body and a warm trim, the
## polygonal pack ships one flat surface); mapping every imported surface onto
## the three project materials is what stops a mixed build reading as separate
## objects. Saturated warm surfaces keep the accent, dark hardware goes to
## gun_mat_dark, everything else is the printed body. Authored emissive
## materials (the tactical light's lens) and the palette resources themselves
## pass through untouched.
static func normalise_palette(node: Node) -> void:
	for child in node.get_children():
		normalise_palette(child)
	if not node is MeshInstance3D:
		return
	var instance := node as MeshInstance3D
	if instance.material_override is StandardMaterial3D:
		instance.material_override = palette_material(instance.material_override as StandardMaterial3D)
		return
	if instance.mesh == null:
		return
	for surface in instance.mesh.get_surface_count():
		var source := instance.mesh.surface_get_material(surface)
		if source is StandardMaterial3D:
			instance.set_surface_override_material(surface,
				palette_material(source as StandardMaterial3D))


## The palette member a surface belongs to. Palette resources and emissive
## materials are returned as-is so authored detail and glow survive.
static func palette_material(source: StandardMaterial3D) -> StandardMaterial3D:
	if source == null:
		return PALETTE_BODY
	if source.resource_path.begins_with(PALETTE_PREFIX):
		return source
	if source.emission_enabled and source.emission_energy_multiplier > 0.0:
		return source
	var colour := source.albedo_color
	if is_accent(colour):
		return PALETTE_ACCENT
	if colour.get_luminance() < DARK_LUMINANCE:
		return PALETTE_DARK
	return PALETTE_BODY


## Warm, saturated trim: the orange bands the packs ship and the project's own
## accent share this test.
static func is_accent(colour: Color) -> bool:
	return colour.s > 0.35 and colour.v > 0.35 and (colour.h < 0.16 or colour.h > 0.88)


static func _ensure_material_contract(node: Node, cache: Dictionary) -> void:
	for child in node.get_children():
		_ensure_material_contract(child, cache)
	if not node is MeshInstance3D:
		return
	var instance := node as MeshInstance3D
	var mesh := instance.mesh
	if mesh == null:
		return
	if instance.material_override != null:
		return
	var count := mesh.get_surface_count()
	if count == 0:
		return
	if count == 1:
		instance.material_override = _surface_material(mesh, 0, cache)
		return
	if instance.get_child_count() > 0:
		# Preserve authored child nodes; this mesh can only be flattened.
		instance.material_override = _surface_material(mesh, 0, cache)
		return
	var parent := instance.get_parent()
	if parent == null:
		instance.material_override = _surface_material(mesh, 0, cache)
		return
	var surfaces: Array[Array] = []
	for surface in count:
		var arrays := mesh.surface_get_arrays(surface)
		if arrays.is_empty():
			instance.material_override = _surface_material(mesh, 0, cache)
			return
		surfaces.append(arrays)
	for surface in count:
		var surface_mesh := ArrayMesh.new()
		surface_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surfaces[surface])
		var clone := instance.duplicate() as MeshInstance3D
		clone.name = "%s_s%d" % [instance.name, surface]
		clone.mesh = surface_mesh
		clone.material_override = _surface_material(mesh, surface, cache)
		clone.set_surface_override_material(0, null)
		parent.add_child(clone)
	parent.remove_child(instance)
	instance.free()


static func _surface_material(mesh: Mesh, surface: int,
		cache: Dictionary) -> StandardMaterial3D:
	var source := mesh.surface_get_material(surface)
	if source is StandardMaterial3D:
		return source as StandardMaterial3D
	return fallback_material(cache)


static func fallback_material(cache: Dictionary) -> StandardMaterial3D:
	var key := &"__fallback"
	if cache.has(key):
		return cache[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.52, 0.55, 0.6)
	material.metallic = 0.16
	material.roughness = 0.72
	cache[key] = material
	return material

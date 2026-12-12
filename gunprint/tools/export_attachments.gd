extends Node
## Writes every shipped attachment as a Blender-ready `.glb`.
##
##   ./tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . \
##       res://tools/export_attachments.tscn
##
## Output is `blender/attachments/<part_id>.glb`, one file per `PartDef` in the
## catalog. Each file is the part exactly as the game draws it: metres, +X
## forward, +Y up, origin at the grid anchor the assembler places it at, after
## `GunFit` has applied the
## authored fit, the visual scale and the saved visual offset. The mesh vertices
## are baked into part space, so a Blender object opens at 100% scale with no
## parent empties or inherited transforms to clean up.
##
## A `.gdignore` is written into the folder before the first file, so Godot never
## imports the exports: picking one up in Blender and saving over it cannot add
## an `.import` sidecar or drag the working file into the game's resource pool.
## Rerun the tool after editing a wrapper scene. The tool reads the live catalog,
## so it needs the project's autoloads and runs as a scene, not as `-s`.

const GunMaterialContract := preload("res://game/player/gun_material_contract.gd")

const OUT := "res://blender/attachments"
const GDIGNORE := "blender/attachments/.gdignore"


func _ready() -> void:
	var absolute := ProjectSettings.globalize_path(OUT)
	var error := DirAccess.make_dir_recursive_absolute(absolute)
	if error != OK and error != ERR_ALREADY_EXISTS:
		printerr("cannot create %s: %s" % [OUT, error_string(error)])
		get_tree().quit(1)
		return
	_write_gdignore()
	var parts: Array[PartDef] = GameState.catalog.duplicate()
	parts.sort_custom(func(a: PartDef, b: PartDef) -> bool: return String(a.id) < String(b.id))
	print("=== EXPORT ATTACHMENTS === %d catalog parts" % parts.size())
	var written := 0
	var skipped: Array[String] = []
	for part in parts:
		if part == null or part.visual_scene == null:
			skipped.append(String(part.id) if part != null else "<null>")
			continue
		if _export(part):
			written += 1
	print("wrote %d glb files to %s" % [written, OUT])
	if not skipped.is_empty():
		printerr("no visual wrapper for: %s" % str(skipped))
	# A partial run is a failure: one bad part must not leave a folder that
	# looks complete because the other 44 succeeded.
	if written != parts.size():
		printerr("only %d of %d parts exported" % [written, parts.size()])
	get_tree().quit(0 if written == parts.size() and skipped.is_empty() else 1)


func _write_gdignore() -> void:
	# An empty .gdignore is the marker; the editor and headless importers both
	# skip a directory that holds one.
	var file := FileAccess.open(ProjectSettings.globalize_path(GDIGNORE), FileAccess.WRITE)
	if file == null:
		printerr("cannot write %s" % GDIGNORE)
		return
	file.close()


func _export(part: PartDef) -> bool:
	var holder := Node3D.new()
	holder.name = "ExportHolder"
	add_child(holder)
	var visual := part.visual_scene.instantiate() as Node3D
	if visual == null:
		printerr("%s: visual scene is not a Node3D" % part.id)
		holder.free()
		return false
	visual.name = String(part.id)
	holder.add_child(visual)
	# Same pass the assembler runs, without the filament tint: the export is the
	# neutral part, and a build's colour stays a runtime choice.
	GunFit.fit_visual(visual, part)
	GunMaterialContract.prepare(visual)
	GunAssembler.apply_visual_material(visual, part.visual_material)
	var baked := Node3D.new()
	baked.name = String(part.id)
	var holder_inverse := holder.global_transform.affine_inverse()
	for node in visual.find_children("*", "MeshInstance3D", true, false):
		_bake_instance(holder_inverse, node as MeshInstance3D, baked)
	holder.free()

	var path := "%s/%s.glb" % [OUT, part.id]
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var result := document.append_from_scene(baked, state)
	if result == OK:
		result = document.write_to_filesystem(state, path)
	var meshes := _mesh_count(baked)
	var box := GunFit.visual_bounds(baked)
	baked.free()
	if result != OK:
		printerr("%s: glTF write failed (%s)" % [path, error_string(result)])
		return false
	# Round trip the file through the importer: a written file that cannot be
	# read back is not a usable Blender export, whatever append_from_scene said.
	var verify_state := GLTFState.new()
	var verify_document := GLTFDocument.new()
	var read := verify_document.append_from_file(path, verify_state)
	var verified := 0
	if read == OK:
		var scene := verify_document.generate_scene(verify_state)
		if scene != null:
			verified = _mesh_count(scene)
			scene.free()
	# An empty file round-trips perfectly (0 == 0), so require at least one
	# mesh: that is exactly how a primitive-mesh API mistake once shipped 23
	# empty exports that all printed ok.
	var healthy := meshes > 0 and verified == meshes
	var flag := "ok" if healthy else "FAIL"
	print("  [%-4s] %-24s %2d meshes  %s" % [flag, part.id, meshes,
		str(box.size.snapped(Vector3.ONE * 0.0001))])
	return healthy


## One MeshInstance per source surface, vertices baked into part space. The
## assembler's fit is a node scale; writing it into vertices is what lets a
## Blender import open clean instead of inheriting a 4x object scale.
##
## Normals use the inverse transpose, not SurfaceTool's raw-basis append_from:
## the fitted wrappers carry non-uniform scales (the pack compensator is
## 1 x 2.2 x 2.2), and the raw basis tilts a baked normal away from the
## direction the game lights it. Tangents are surface directions, so they
## follow the model basis and are Gram-Schmidt'd against the baked normal. A
## collapsed source row gets a perpendicular fallback: dropping the array would
## make the glTF writer regenerate tangents from the same bad source row.
func _bake_instance(holder_inverse: Transform3D, instance: MeshInstance3D,
		parent: Node3D) -> void:
	var mesh := instance.mesh
	if mesh == null:
		return
	var transform := holder_inverse * instance.global_transform
	var normal_basis := transform.basis.inverse().transposed()
	for surface in mesh.get_surface_count():
		var material: Material = instance.material_override
		if material == null:
			material = instance.get_surface_override_material(surface)
		if material == null:
			material = mesh.surface_get_material(surface)
		var arrays := mesh.surface_get_arrays(surface)
		if arrays.is_empty():
			continue
		var vertices = arrays[Mesh.ARRAY_VERTEX]
		if vertices is PackedVector3Array:
			var points: PackedVector3Array = vertices
			for index in points.size():
				points[index] = transform * points[index]
			arrays[Mesh.ARRAY_VERTEX] = points
		var baked_normals := PackedVector3Array()
		var normals = arrays[Mesh.ARRAY_NORMAL]
		if normals is PackedVector3Array:
			baked_normals = normals
			for index in baked_normals.size():
				baked_normals[index] = (normal_basis * baked_normals[index]).normalized()
			arrays[Mesh.ARRAY_NORMAL] = baked_normals
		var tangents = arrays[Mesh.ARRAY_TANGENT]
		if tangents is PackedFloat32Array \
				and baked_normals.size() == (tangents as PackedFloat32Array).size() / 4:
			# A tangent is a surface direction, so it follows the model basis, not
			# the normal matrix. Gram-Schmidt it against the baked normal. A source
			# row parallel to its normal (the pack sights ship one) cannot be
			# orthogonalized, and dropping the array only makes the glTF writer
			# regenerate that same row, so supply a perpendicular instead.
			var rows: PackedFloat32Array = tangents
			for index in range(0, rows.size(), 4):
				var normal: Vector3 = baked_normals[index / 4]
				var tangent := (transform.basis * Vector3(rows[index], rows[index + 1],
					rows[index + 2]))
				tangent -= normal * normal.dot(tangent)
				tangent = _perpendicular(normal) if tangent.length_squared() < 0.000001 \
					else tangent.normalized()
				rows[index] = tangent.x
				rows[index + 1] = tangent.y
				rows[index + 2] = tangent.z
			arrays[Mesh.ARRAY_TANGENT] = rows
		elif tangents is PackedFloat32Array:
			# No matching normals to build a frame from; leave none rather than
			# ship a transform of the wrong count.
			arrays.erase(Mesh.ARRAY_TANGENT)
		var baked := ArrayMesh.new()
		# Every wrapper surface is triangles: the authored scenes use BoxMesh and
		# CylinderMesh, the pack wrappers are glTF meshes. Primitive meshes do not
		# expose surface_get_primitive_type, so name the type explicitly.
		baked.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if baked.get_surface_count() == 0:
			continue
		baked.surface_set_material(0, material)
		var node := MeshInstance3D.new()
		node.name = String(instance.name) if mesh.get_surface_count() == 1 \
			else "%s_s%d" % [instance.name, surface]
		node.mesh = baked
		parent.add_child(node)


## Any unit tangent perpendicular to [param normal], used when the source row
## carries no usable direction.
func _perpendicular(normal: Vector3) -> Vector3:
	if normal.length_squared() < 0.000001:
		return Vector3.RIGHT
	var axis := Vector3.RIGHT if absf(normal.x) < 0.9 else Vector3.UP
	return axis.cross(normal).normalized()


func _mesh_count(node: Node) -> int:
	var count := 1 if node is MeshInstance3D and (node as MeshInstance3D).mesh != null else 0
	for child in node.get_children():
		count += _mesh_count(child)
	return count


@tool
class_name BannerFlag
extends Node3D
## A hanging wall banner with real folds.
##
## The KayKit banner was a flat red card with no thickness, no rod and no
## shadow, and it read as a painted rectangle from every room distance. The
## cloth here is a small generated grid with a swallowtail hem; the rod,
## brackets and finials give it a silhouette and a reason to hang.
##
## Purely decorative: no collider, no light and no gameplay state. The scene
## path is still `scenes/props/kaykit_banner.tscn` because the procedural and
## authored placement paths both name it.

const CLOTH_SHADER := preload("res://assets/shaders/banner_cloth.gdshader")
const WIDTH := 1.20
const HEIGHT := 2.45
const TOP := 3.23
const SEGMENTS_X := 12
const SEGMENTS_Y := 9
const ROD_Y := TOP + 0.03
## The wall panel's inner face is 0.219 m from the wall plane; a cloth closer
## than that is swallowed by the slats. The hanging plane clears it by ~10 cm.
## The rod sits in front of the top hem so it reads as the hanger rather than
## disappearing inside the folds; the brackets stand outside the cloth edge.
const ROD_Z := 0.38
const BRACKET_Z := 0.27
const BRACKET_X := WIDTH * 0.5 + 0.06

## One material is enough: the shader has no per-banner uniforms, and a shared
## instance also means the first-use shader compile happens once per session.
static var _shared_cloth: ShaderMaterial

var _built := false


func _ready() -> void:
	_build()


func _build() -> void:
	if _built:
		return
	_built = true
	var cloth := MeshInstance3D.new()
	cloth.name = "Cloth"
	cloth.mesh = _cloth_mesh()
	cloth.material_override = _cloth_material()
	# Banners hang flat against a wall; their shadow would only cost a shadow
	# draw without changing the room silhouette.
	cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cloth)
	_add_rod()
	# The cloth and hanger are shallow relief on a wall; they receive SDFGI but
	# must not occlude the room's indirect light.
	GIContract.disable_dynamic(self)


func _cloth_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var columns := SEGMENTS_X + 1
	for row in SEGMENTS_Y + 1:
		var v := float(row) / float(SEGMENTS_Y)
		for column in columns:
			var u := float(column) / float(SEGMENTS_X)
			var x := (u - 0.5) * WIDTH * (1.0 - 0.04 * v)
			var y := TOP - HEIGHT * v
			if row == SEGMENTS_Y:
				# A swallowtail: the centre of the hem rides up into two points.
				y += 0.30 * (1.0 - absf(u * 2.0 - 1.0))
			# Three soft vertical folds, deepest at the free hem, plus a slight
			# belly so the middle of the cloth stands off the wall.
			var z := ROD_Z + sin(u * PI * 3.0 + 0.4) * 0.035 * (0.25 + v * 0.75)
			z += sin(v * PI) * 0.020
			surface.set_uv(Vector2(u, v))
			surface.add_vertex(Vector3(x, y, z))
	for row in SEGMENTS_Y:
		for column in SEGMENTS_X:
			var index := row * columns + column
			var below := index + columns
			surface.add_index(index)
			surface.add_index(below)
			surface.add_index(index + 1)
			surface.add_index(index + 1)
			surface.add_index(below)
			surface.add_index(below + 1)
	surface.generate_normals()
	return surface.commit()


func _cloth_material() -> ShaderMaterial:
	if _shared_cloth == null:
		_shared_cloth = ShaderMaterial.new()
		_shared_cloth.shader = CLOTH_SHADER
	return _shared_cloth


## The hanger: a bronze rod in front of the top hem, two wall brackets outside
## the cloth edge and two finials. Two MultiMeshes keep it at four draws.
func _add_rod() -> void:
	# A near-black rod vanished against the wall; bronze catches the torch pool.
	var metal := DungeonMaterials.bronze_material()
	var rod := MeshInstance3D.new()
	rod.name = "Rod"
	var rod_mesh := CylinderMesh.new()
	rod_mesh.top_radius = 0.045
	rod_mesh.bottom_radius = 0.045
	rod_mesh.height = WIDTH + 0.30
	rod_mesh.radial_segments = 8
	rod_mesh.rings = 1
	rod.mesh = rod_mesh
	rod.rotation_degrees.z = 90.0
	rod.position = Vector3(0.0, ROD_Y, ROD_Z)
	rod.material_override = metal
	rod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rod)
	var bracket_mesh := BoxMesh.new()
	bracket_mesh.size = Vector3(0.055, 0.055, 0.22)
	var bracket_transforms: Array = []
	for side: float in [-1.0, 1.0]:
		bracket_transforms.append(Transform3D(
			Basis(), Vector3(side * BRACKET_X, ROD_Y, BRACKET_Z)))
	_add_multimesh(bracket_mesh, bracket_transforms, metal, "Brackets")
	var finial_mesh := SphereMesh.new()
	finial_mesh.radius = 0.07
	finial_mesh.height = 0.14
	finial_mesh.radial_segments = 8
	finial_mesh.rings = 4
	var finial_transforms: Array = []
	for side: float in [-1.0, 1.0]:
		finial_transforms.append(Transform3D(
			Basis(), Vector3(side * (WIDTH * 0.5 + 0.15), ROD_Y, ROD_Z)))
	_add_multimesh(finial_mesh, finial_transforms, metal, "Finials")


func _add_multimesh(mesh: Mesh, transforms: Array, material: Material,
		node_name: String) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)

extends Node3D
## Contact sheet for the Polygonal Modern Weapons Collection 1 candidates.
## Lays every staged GLB on a grid, normalises its size and renders one still so
## the grenade and knife variants can be told apart before anything is adopted.

const DIR := "res://tools/pack_preview"
const OUT := "res://screenshots/pack_polygonal_contact_sheet.png"

var _camera: Camera3D


func _ready() -> void:
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 9.6
	_camera.current = true
	add_child(_camera)
	_camera.position = Vector3(0.0, 0.2, 10.0)
	_camera.look_at(Vector3(0.0, 0.0, 0.0), Vector3.UP)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-38.0, -28.0, 0.0)
	light.light_energy = 1.15
	add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15.0, 145.0, 0.0)
	fill.light_energy = 0.45
	add_child(fill)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.055, 0.06, 0.07)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.64)
	e.ambient_light_energy = 0.55
	env.environment = e
	add_child(env)

	var files := DirAccess.get_files_at(DIR)
	var names: Array[String] = []
	for f in files:
		if f.ends_with(".glb"):
			names.append(f.get_basename())
	names.sort()
	print("[pack] %d assets" % names.size())

	var cols := 6
	for i in names.size():
		var col := i % cols
		var row := i / cols
		var cell := Vector3((float(col) - 2.5) * 2.15, (1.5 - float(row)) * 2.0, 0.0)
		_place(names[i], cell)

	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	print("[pack] write -> ", error_string(img.save_png(ProjectSettings.globalize_path(OUT))))
	get_tree().quit(0)


func _place(asset: String, cell: Vector3) -> void:
	var packed := load("%s/%s.glb" % [DIR, asset]) as PackedScene
	if packed == null:
		print("[pack] missing ", asset)
		return
	var root := packed.instantiate() as Node3D
	add_child(root)
	root.rotation_degrees.y = 28.0

	var merged := AABB()
	var first := true
	for mi in _meshes(root):
		var box := mi.global_transform * mi.get_aabb()
		merged = box if first else merged.merge(box)
		first = false
		mi.material_override = _gunmetal()

	var extent := maxf(merged.size.x, maxf(merged.size.y, merged.size.z))
	if extent > 0.00001:
		var s := 0.95 / extent
		root.scale = Vector3.ONE * s
		root.position = cell - merged.get_center() * s

	var label := Label3D.new()
	label.text = asset
	label.font_size = 44
	label.pixel_size = 0.0026
	label.modulate = Color(0.86, 0.9, 0.97)
	label.outline_size = 6
	label.position = cell + Vector3(0.0, -0.78, 0.0)
	add_child(label)


func _meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		out.append_array(_meshes(child))
	return out


func _gunmetal() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.42, 0.45, 0.5)
	m.metallic = 0.25
	m.roughness = 0.62
	return m

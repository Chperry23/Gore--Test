class_name DecalPool
extends Node3D
## Ground detail with a hard budget. Rooms are rebuilt on every visit, so the
## pool is freed with the room; within one room, old marks are recycled rather
## than letting a long fight turn the floor into a dark carpet.
##
## Grime and scorch are floor Decals with an alpha-faded procedural texture.
## Puddles are a glossy transparent floor plane instead: Godot's Decal has no
## roughness property (it takes an ORM texture), and a plane gives the wet
## Crypt floor a real specular highlight for much less setup. Wall patches were
## removed: the offset alpha quads read as floating cards against the kit slats.

const CAP := 18

static var _grime: ImageTexture
static var _puddle: ImageTexture
static var _scorch: ImageTexture
static var _puddle_material: StandardMaterial3D

var _marks: Array[Node3D] = []
var scorch_marks := 0


func _ready() -> void:
	add_to_group(&"decal_pool")
	_build_textures()


func add_ground(kind: String, position: Vector3, size: float) -> void:
	if kind == "puddle":
		_add_puddle(position, size)
	elif kind == "grime" or kind == "scorch":
		_add_decal(kind, position, size)
	else:
		push_error("DecalPool.add_ground: unsupported kind '%s'" % kind)
		return
	_trim()


func _trim() -> void:
	while _marks.size() > CAP:
		var oldest: Node3D = _marks.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()


func _add_decal(kind: String, position: Vector3, size: float) -> void:
	var decal := Decal.new()
	decal.set_meta(&"decal_kind", kind)
	decal.texture_albedo = _scorch if kind == "scorch" else _grime
	decal.size = Vector3(size, 1.2, size)
	decal.albedo_mix = 0.8
	decal.modulate = Color(1.0, 1.0, 1.0, 0.72 if kind == "scorch" else 0.5)
	if kind == "scorch":
		scorch_marks += 1
	decal.upper_fade = 0.15
	decal.lower_fade = 0.35
	decal.normal_fade = 0.4
	decal.distance_fade_enabled = true
	decal.distance_fade_begin = 20.0
	decal.distance_fade_length = 8.0
	add_child(decal)
	decal.global_position = position + Vector3(0, 0.55, 0)
	_marks.append(decal)


func _add_puddle(position: Vector3, size: float) -> void:
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(size, size)
	plane.mesh = mesh
	plane.material_override = _puddle_material
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plane)
	plane.global_position = position + Vector3(0, 0.015, 0)
	_marks.append(plane)


func _build_textures() -> void:
	if _grime == null:
		_grime = _image_texture(_grime_image(96))
		_scorch = _image_texture(_scorch_image(96))
		_puddle = _image_texture(_puddle_image(128))
		_puddle_material = StandardMaterial3D.new()
		_puddle_material.albedo_texture = _puddle
		_puddle_material.albedo_color = Color(0.055, 0.075, 0.095, 1.0)
		_puddle_material.roughness = 0.06
		_puddle_material.metallic = 0.0
		_puddle_material.metallic_specular = 0.85
		_puddle_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_puddle_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _grime_image(size: int) -> Image:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var edge := _edge_fade(x, y, size, 0.22)
			var noise := _hash(x, y, 11)
			var alpha := edge * smoothstep(0.38, 0.82, noise) * 0.8
			image.set_pixel(x, y, Color(0.20, 0.17, 0.13, alpha))
	return image


func _scorch_image(size: int) -> Image:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size * 0.5, size * 0.5)
	for y in size:
		for x in size:
			var distance := Vector2(x + 0.5, y + 0.5).distance_to(center) / (size * 0.5)
			var noise := _hash(x, y, 23)
			var alpha := (1.0 - smoothstep(0.25, 0.95, distance)) * (0.55 + noise * 0.45)
			image.set_pixel(x, y, Color(0.025, 0.020, 0.018, alpha * 0.9))
	return image


func _puddle_image(size: int) -> Image:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size * 0.5, size * 0.5)
	for y in size:
		for x in size:
			var offset := Vector2(x + 0.5, y + 0.5) - center
			var angle := offset.angle()
			var wobble := 1.0 + sin(angle * 5.0 + 1.3) * 0.08 + sin(angle * 9.0) * 0.04
			var distance := offset.length() / (size * 0.5) * wobble
			var alpha := 1.0 - smoothstep(0.68, 0.92, distance)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return image


func _edge_fade(x: int, y: int, size: int, margin: float) -> float:
	var near := mini(mini(x, y), mini(size - 1 - x, size - 1 - y))
	return smoothstep(0.0, size * margin, float(near))


func _hash(x: int, y: int, seed_value: int) -> float:
	var value := sin(float(x) * 12.9898 + float(y) * 78.233 + float(seed_value)) * 43758.5453
	return fposmod(value, 1.0)


func _image_texture(image: Image) -> ImageTexture:
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

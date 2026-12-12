class_name FxAssets
extends RefCounted
## Shared, generated particle art. A 64px soft dot is enough for dust, embers
## and sparks; generating it means no extra texture import and no chance of a
## magenta fallback when the project is opened on a clean machine.

## Vendored CC0 sprites (see THIRD-PARTY.md). They are imported, not generated,
## because a maths gradient reads as a soft dot but never as dust or a splat:
## the shape has to come from real art. They ship grayscale so the vertex tint
## owns the hue and one texture serves every zone.
const DUST_01 := preload("res://assets/vfx/dust_01.png")
const DUST_02 := preload("res://assets/vfx/dust_02.png")
const DUST_03 := preload("res://assets/vfx/dust_03.png")
const BLOOD_SPRAY := preload("res://assets/vfx/blood_spray.png")
const BLOOD_DECAL := preload("res://assets/vfx/blood_decal.png")

static var _dot: ImageTexture
static var _materials := {}
static var _sprite_materials := {}


static func soft_dot() -> ImageTexture:
	if _dot != null:
		return _dot
	var size := 64
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := size * 0.5
	for y in size:
		for x in size:
			var distance := Vector2(x + 0.5 - half, y + 0.5 - half).length() / half
			var alpha := clampf(1.0 - distance, 0.0, 1.0)
			alpha = alpha * alpha * (3.0 - 2.0 * alpha)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_dot = ImageTexture.create_from_image(image)
	return _dot


static func particle_material(color: Color) -> StandardMaterial3D:
	# to_html() clamps HDR values, which made two different ember colours share
	# one material. Key the full float RGBA so overbright tints stay distinct.
	var key := "%.6f_%.6f_%.6f_%.6f" % [color.r, color.g, color.b, color.a]
	if _materials.has(key):
		return _materials[key]
	var made := StandardMaterial3D.new()
	made.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	made.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	made.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	made.vertex_color_use_as_albedo = true
	made.albedo_texture = soft_dot()
	made.albedo_color = color
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_materials[key] = made
	return made


## The same material recipe as [method particle_material], but with a vendored
## sprite instead of the generated dot. Kept separate so sparks and embers keep
## the cheap generated texture they were tuned against.
static func sprite_material(texture: Texture2D, color: Color) -> StandardMaterial3D:
	if texture == null:
		return particle_material(color)
	var key := "%s|%.6f_%.6f_%.6f_%.6f" % [texture.resource_path, color.r, color.g,
		color.b, color.a]
	if _sprite_materials.has(key):
		return _sprite_materials[key] as StandardMaterial3D
	var made := StandardMaterial3D.new()
	made.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	made.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	made.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	made.vertex_color_use_as_albedo = true
	made.albedo_texture = texture
	made.albedo_color = color
	made.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	# Particle quads are coplanar-ish and never need to write depth; letting
	# them do so is what causes the classic grey square against other alpha.
	made.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_sprite_materials[key] = made
	return made


static func quad(size: float, color: Color) -> QuadMesh:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(size, size)
	mesh.material = particle_material(color)
	return mesh


## A quad carrying a vendored sprite. Blood and dust use this so the silhouette
## is a real spray or puff instead of a hard-edged square.
static func sprite_quad(size: float, texture: Texture2D, color: Color) -> QuadMesh:
	var mesh := QuadMesh.new()
	mesh.size = Vector2(size, size)
	mesh.material = sprite_material(texture, color)
	return mesh
